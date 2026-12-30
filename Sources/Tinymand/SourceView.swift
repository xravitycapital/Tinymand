import SwiftUI
import HubCore

struct FileDetails: View {
    @EnvironmentObject var store: Store
    var item: Tool
    var name: String
    var path: String
    @State private var copied = false
    var body: some View {
        let file = FileInfo(path)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(name).fontWeight(.semibold)
                Spacer()
                SmallButton(icon:"folder",name:L("在访达中显示")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])
                }
            }
            Text(compactPath(path)).textSelection(.enabled).font(.system(size:12,design:.monospaced))
                .foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if file.bytes == nil {
                Label(L("文件不可用，请检查路径和访问权限"),systemImage:"exclamationmark.triangle").foregroundStyle(Color.warn)
            } else {
                date(L("创建时间"),file.created)
                date(L("修改时间"),file.modified)
                HStack {
                    Text(L("文件属性"))
                    Spacer()
                    Text("\(file.bytes ?? 0) B  ·  " + (file.executable ? L("可执行") : L("无执行权限")))
                }.foregroundStyle(Color.muted).font(.system(size:12))
            }
            VStack(alignment:.leading,spacing:6) {
                let link = item.conversation(path)
                HStack(spacing:7) {
                    Image(systemName:"bubble.left.and.bubble.right")
                    Text(L("关联对话"))
                    Spacer()
                    if let link, !link.isEmpty { Text(link.client.rawValue).font(.caption).foregroundStyle(Color.muted) }
                    SmallButton(icon:"square.and.pencil",name:L("编辑关联对话")) { store.sheet = .source(item,path) }
                }.foregroundStyle(Color.link)
                if let link, !link.isEmpty {
                    Text(link.displayName).fontWeight(.medium).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    if let hint = link.hint { Text(hint).font(.caption).foregroundStyle(Color.muted) }
                    if !link.thread.isEmpty {
                        HStack {
                            if let url = link.url {
                                Button(L("打开对话 ↗")) {
                                    if !NSWorkspace.shared.open(url) { store.alert(L("无法打开 Codex"),L("可复制对话 ID，再去 Codex 查找。")) }
                                }.buttonStyle(.plain).foregroundStyle(Color.link)
                            }
                            Button(copied ? L("已复制") : L("复制对话 ID")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(link.thread,forType:.string)
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline:.now()+1.6) { copied = false }
                            }.buttonStyle(.plain).foregroundStyle(Color.muted).help(link.thread)
                        }.font(.system(size:12)).padding(.top,3)
                    }
                } else {
                    Button(L("尚未关联 · 添加对话")) { store.sheet = .source(item,path) }
                        .buttonStyle(.plain).foregroundStyle(Color.muted)
                }
            }.padding(.horizontal,11).padding(.vertical,9).background(Color.hoverFill.opacity(0.53),in:RoundedRectangle(cornerRadius:7))
        }
    }
    private func date(_ label: String, _ date: Date?) -> some View {
        HStack {
            Text(label).foregroundStyle(Color.muted)
            Spacer()
            if let date {
                Text(date.formatted(.verbatim("\(year: .defaultDigits)-\(month:.twoDigits)-\(day:.twoDigits) \(hour:.twoDigits(clock:.twentyFourHour,hourCycle:.zeroBased)):\(minute:.twoDigits):\(second:.twoDigits)",timeZone:.current,calendar:.current)))
                    .monospacedDigit().textSelection(.enabled)
            } else { Text(L("未知")) }
        }.font(.system(size:12))
    }
}
struct EditSource: View {
    @EnvironmentObject var store: Store
    let item: Tool
    let path: String
    @State private var chat: Conversation
    @State private var both = false
    init(item: Tool,path: String) {
        self.item = item
        self.path = path
        _chat = State(initialValue:item.conversation(path) ?? Conversation())
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(L("关联对话")).font(.title2.bold())
            Text(URL(fileURLWithPath:path).lastPathComponent).foregroundStyle(Color.muted)
            Picker(L("助手"),selection:$chat.client) {
                ForEach(Conversation.Client.allCases,id:\.self) { client in Text(client.rawValue).tag(client) }
            }.pickerStyle(.menu)
            TextField(L("对话标题"),text:$chat.title)
            TextField(L("对话 ID 或 Codex 对话链接（可选）"),text:$chat.thread)
            Text(L("仅在本机保存标题和 ID。Codex 可按 ID 打开，Claude 可复制会话 ID。")).font(.caption).foregroundStyle(Color.muted)
            if item.files.count > 1 { Toggle(L("同时应用到两个脚本"),isOn:$both) }
            HStack {
                Button(L("取消关联")) { apply(Conversation()) }
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("保存")) {
                    chat.title = chat.title.trimmingCharacters(in:.whitespacesAndNewlines)
                    chat.thread = chat.thread.trimmingCharacters(in:.whitespacesAndNewlines)
                    if chat.thread.hasPrefix("codex://threads/") {
                        chat.thread = String(chat.thread.dropFirst("codex://threads/".count))
                        chat.client = .codex
                    }
                    guard !chat.isEmpty,chat.thread.isEmpty || (chat.client == .codex ? UUID(uuidString:chat.thread) != nil : chat.thread.range(of:#"^[A-Za-z0-9_-]{1,128}\z"#,options:.regularExpression) != nil) else {
                        store.alert(L("请检查对话信息"),chat.client == .codex ? L("至少填写标题或 ID。ID 需为有效的 UUID。") : L("请检查对话信息")); return
                    }
                    chat.hint = nil
                    apply(chat)
                }.buttonStyle(ActionStyle())
            }
        }.textFieldStyle(.roundedBorder).padding(24).frame(width:500)
    }
    func apply(_ value: Conversation) {
        guard var current = store.data.items.first(where:{ $0.id == item.id }) else { return }
        for file in (both ? current.files : [path]) { current.link(value,to:file); current.background?[file] = nil }
        store.put(current); store.sheet = nil
        store.traceIfAllowed()
    }
}
