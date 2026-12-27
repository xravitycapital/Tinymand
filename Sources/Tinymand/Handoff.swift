import SwiftUI
import HubCore

/// Prepares a request for help. The user copies and sends it. Tinymand never contacts an assistant.
enum Handoff {
    static func text(_ item: Tool, _ record: HubCore.Record, includePath:Bool = false, includeContext:Bool = false) -> String {
        let stop = record.action == .stop && item.stopPath != nil
        let path = stop ? item.stopPath! : item.path
        let past = item.background?[path].flatMap { $0.found ? $0 : nil }
        var parts = [stop ? L("「%@」关闭时出错了，请帮我修好。",item.title) : L("「%@」运行失败了，请帮我修好。",item.title)]
        var facts = [L("文件：%@",includePath ? path : URL(fileURLWithPath:path).lastPathComponent),
                     L("结果：%@（%@）",L(record.result),record.date.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier:LocaleSettings.code))))]
        let purpose = item.note.isEmpty ? past?.told ?? "" : item.note
        if includeContext && !purpose.isEmpty { facts.append(L("它原本的用途：%@",purpose)) }
        if includeContext,let ask = past?.ask { facts.append(L("当初我的要求：%@",ask)) }
        parts.append(facts.joined(separator:"\n"))
        let output = String(Excerpt.redact(record.output).suffix(3000)).trimmingCharacters(in:.whitespacesAndNewlines)
        if output.isEmpty {
            parts.append(item.mode == .terminal ? L("它在终端窗口里运行，这里没有记录到报错文字。需要的话请先向我要。") : L("它没有留下报错文字。"))
        } else { parts.append(L("报错内容（最后一部分）：") + "\n```\n" + output.replacingOccurrences(of:"```",with:"'''") + "\n```") }
        parts.append(L("请先读这个文件，找出原因，再做最小的修改，不要动其他文件。改好后告诉我原因和改了什么，先不要替我运行。"))
        let text = Excerpt.redact(parts.joined(separator:"\n\n"))
        return includePath ? text : text.replacingOccurrences(of:path,with:URL(fileURLWithPath:path).lastPathComponent)
            .replacingOccurrences(of:#"(?m)(?:~?/(?:Users|Volumes|private|tmp|home|var|opt|Applications)/|~/)[^\n]*"#,with:"[...]",options:.regularExpression)
    }
    /// Where the conversation can be continued, if this Mac can open it.
    static func place(_ item: Tool, action:HubCore.Action = .start) -> (name:String,title:String?,open:(() -> Void)?) {
        let path = action == .stop ? item.stopPath ?? item.path : item.path
        let chat = item.conversation(path)
        if let url = chat?.url, NSWorkspace.shared.urlForApplication(toOpen:url) != nil {
            return ("Codex",chat?.title.isEmpty == false ? chat?.title : nil,{ NSWorkspace.shared.open(url) })
        }
        if chat?.client == .claude, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.anthropic.claudefordesktop") {
            return ("Claude",chat?.title.isEmpty == false ? chat?.title : nil,{ NSWorkspace.shared.openApplication(at:app,configuration:.init()) })
        }
        return (item.background?[path].flatMap { $0.found ? $0.source : nil } ?? L("助手"),chat?.title,nil)
    }
}
extension Store {
    /// Whether the script itself went wrong. What Tinymand refused or could not confirm is not for the assistant to repair.
    func fixable(_ record: HubCore.Record) -> Bool {
        record.failed && !["未能执行","终端打开失败",L("无法确认服务")].contains(record.result) && data.items.first { $0.id == record.tool }?.isScript == true
    }
    func askForHelp(_ record: HubCore.Record) {
        guard let item = data.items.first(where:{ $0.id == record.tool }) else { return }
        // Shown where the button was pressed, like every other short step.
        present(.fix(item,record))
    }
}
struct HandoffSheet: View {
    @EnvironmentObject var store: Store
    let item: Tool
    let record: HubCore.Record
    @State private var copied = false
    @State private var path = false
    @State private var context = false
    var body: some View {
        let place = Handoff.place(item,action:record.action), text = Handoff.text(item,record,includePath:path,includeContext:context)
        VStack(alignment:.leading,spacing:13) {
            VStack(alignment:.leading,spacing:5) {
                Text(L("交给 %@ 修",place.name)).font(.system(size:17,weight:.semibold))
                Text(place.title.map { L("情况已经整理好。复制后，粘贴到对话「%@」里发送。",$0) } ?? L("情况已经整理好。复制后，粘贴到和助手的对话里发送。"))
                    .foregroundStyle(Color.muted).font(.system(size:12.5)).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Toggle(L("附完整路径"),isOn:$path)
                Toggle(L("附用途和原始要求"),isOn:$context)
            }.toggleStyle(.checkbox).font(.callout)
                .onChange(of:path) { copied = false }.onChange(of:context) { copied = false }
            ScrollView {
                Text(text).font(.system(size:12)).lineSpacing(2.5).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }.frame(height:186).background(Color.white.opacity(0.05),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            Text(L("疑似密码和密钥已遮住。发送前请再看一眼，小令不会替你发送。")).font(.system(size:11.5)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(copied ? L("完成") : L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(copied ? L("已复制") : place.open == nil ? L("复制") : L("复制并打开 %@",place.name)) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text,forType:.string)
                    copied = true
                    if store.trouble?.id == record.id { store.trouble = nil }
                    if let open = place.open { store.sheet = nil; store.closeRemote?(); open() }
                }.buttonStyle(ActionStyle()).keyboardShortcut(.defaultAction)
            }
        }.padding(20).sheetWidth(480)
    }
}
/// Says what went wrong and offers the next step, instead of only a red word.
struct TroubleCard: View {
    @EnvironmentObject var store: Store
    let record: HubCore.Record
    var body: some View {
        if let item = store.data.items.first(where:{ $0.id == record.tool }) {
            Notice(close:L("关闭提示")) { store.trouble = nil } content: {
                HStack(alignment:.top,spacing:11) {
                    Glyph(item:item,size:36)
                    VStack(alignment:.leading,spacing:3) {
                        Text(record.action == .stop ? L("关闭没有成功") : L("运行没有成功")).font(.system(size:11.5)).foregroundStyle(Color.warn)
                        Text(item.displayKey).font(.system(size:13.5,weight:.semibold)).lineLimit(1)
                        Text(reason).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                    }.padding(.trailing,18)
                }
                Button(L("交给助手修")) { store.from(.pad) { store.askForHelp(record) } }.buttonStyle(ActionStyle(height:28)).padding(.leading,47)
            }
        }
    }
    private var reason: String {
        let line = record.output.split(separator:"\n").last { !$0.trimmingCharacters(in:.whitespaces).isEmpty }.map { $0.trimmingCharacters(in:.whitespaces) }
        return line.map { Excerpt.redact(String($0.prefix(160))) } ?? L(record.result)
    }
}
