import SwiftUI
import HubCore

extension Readiness {
    var problem:String? {
        if missingFiles { return L("文件无法读取，请检查位置或重新连接硬盘。") }
        if blocked { return L("文件没有执行权限，请核对来源和运行方式。") }
        if missingInterpreter { return L("脚本指定的解释器不可用，请核对脚本第一行。") }
        return nil
    }
    var possibleDependency:String? {
        guard !missing.isEmpty, !missingInterpreter else { return nil }
        let names = missing.filter { $0.range(of:#"^[a-zA-Z0-9._+-]{1,45}$"#,options:.regularExpression) != nil }
        guard !names.isEmpty else { return L("可能缺少依赖。请核对工具的运行环境。") }
        return L("可能缺少 %@。只检查了常用位置，仍可尝试运行。",names.joined(separator:", "))
    }
    func helpText(for item:Tool,web:PageIssue?) -> String {
        let text = [L("请帮我检查一个 Mac 脚本的运行环境。"),L(item.mode.title),problem,
                    possibleDependency,web?.reason,L("请先解释原因和修复步骤，不要运行脚本或安装软件。")]
            .compactMap { $0 }.joined(separator:"\n")
        return Excerpt.redact(text)
    }
}

extension Store {
    func needsRepair(_ item:Tool,_ report:Readiness) -> Bool {
        if report.missingFiles || report.missingInterpreter { return true }
        // Keep the existing first-use shortcut to form input for compatible non-executable scripts.
        return report.blocked && !(pending(item) && facts[item.id]?.advice == .inputForm)
    }

    func diagnose(_ item:Tool, report:Readiness? = nil) {
        guard currentRecord(item.id) == item else { return }
        let report = report ?? Readiness.inspect(item)
        present(.diagnosis(item,report,webIssue(item)))
    }

    /// Re-read on a press. Facts used to draw the key can predate a move or an ejected drive.
    func checkBeforeRun(_ item:Tool) -> Bool {
        let report = Readiness.inspect(item)
        guard needsRepair(item,report) else { return false }
        facts[item.id,default:ToolFacts()].readiness = report
        diagnose(item,report:report)
        return true
    }

    func commitRepair(_ repair:ScriptRepair) {
        let item = repair.original
        guard !busy(item), !online.contains(item.id), item.port.map({ LocalPort().check(port:$0) }) != true else { alert(L("暂时不能修改"),L("请先关闭服务，再重新选择文件。")); return }
        do {
            let next = try repair.confirmed(in:data)
            guard commitSpaces(next) else { return }
            resetWeb(item.id)
            observations[item.id] = nil
            probed.remove(item.id)
            changed.remove(item.id)
            if trouble?.tool == item.id { trouble = nil }
            if completedResult?.run.id == item.id { completedResult = nil }
            memory.forget()
            facts[item.id] = nil
            sheet = nil
            if scope == .pending { navigate(.all) }
            selected = item.id
            tell(L("已找回工具，按键和历史已保留。没有运行脚本。"))
            refreshFacts()
            if checking { refreshAgain = true } else { check() }
        } catch { alert(L("暂时无法确认"),L("文件或按键已变化，请重新选择并确认。")) }
    }
}

struct Diagnosis:View {
    @EnvironmentObject var store:Store
    let item:Tool
    let report:Readiness
    let issue:PageIssue?
    @State private var replacement:ScriptRepair?
    @State private var selected = [String:String]()
    @State private var preview = false
    @State private var copied = false
    @State private var error = ""

    var body: some View {
        if let replacement {
            FirstUse(item:replacement.candidate,files:replacement.scripts,repair:replacement)
        } else {
            VStack(alignment:.leading,spacing:13) {
                HStack {
                    Glyph(item:item,size:32)
                    Text(item.displayKey).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    SmallButton(icon:"xmark",name:L("关闭提示")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                }
                Label(L("运行前检查"),systemImage:"stethoscope").font(.title3.weight(.semibold))
                if let problem = report.problem { Text(problem).foregroundStyle(Color.warn) }
                if let issue { Text(issue.reason) }
                if let hint = report.possibleDependency { Text(hint).foregroundStyle(Color.muted) }
                if !report.hasConcerns && issue == nil { Text(L("未发现阻止运行的问题。")) }
                if report.preventsLaunch {
                    if store.busy(item) || store.online.contains(item.id) {
                        Text(L("请先关闭服务，再重新选择文件。")).foregroundStyle(Color.muted)
                    } else {
                        ForEach(item.files,id:\.self) { path in
                            let script = try? Script.read(path)
                            if selected[path] != nil || script == nil || script?.executable == false || report.missingInterpreter {
                                VStack(alignment:.leading,spacing:6) {
                                    Text((path == item.path ? L("运行脚本") : L("停止脚本")) + " · " + compactPath(selected[path] ?? path))
                                        .font(.caption).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                                    Button(L("重新选择文件")) { choose(path) }.buttonStyle(ActionStyle(height:30))
                                }
                            }
                        }
                    }
                }
                if !error.isEmpty { Text(error).foregroundStyle(Color.warn) }
                HStack {
                    Button(L("刷新状态")) { store.sheet = nil; store.refreshStatus() }.buttonStyle(ActionStyle(primary:false,height:29))
                    if !store.busy(item) {
                        Button(L("编辑工具")) { store.present(.edit(item)) }.buttonStyle(ActionStyle(primary:false,height:29))
                    }
                }
                Rule()
                Button(preview ? L("收起求助说明") : L("预览求助说明")) { preview.toggle() }
                    .buttonStyle(.plain).foregroundStyle(Color.link)
                if preview {
                    let text = report.helpText(for:item,web:issue)
                    ScrollView { Text(text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }.frame(height:86)
                    Button(copied ? L("已复制") : L("复制求助说明")) {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(text,forType:.string)
                    }.buttonStyle(ActionStyle(height:28))
                    Text(L("只复制你看到的文字，不会自动发送或安装。")).font(.caption).foregroundStyle(Color.muted)
                }
            }.font(.callout).fixedSize(horizontal:false,vertical:true).padding(18).sheetWidth(440)
        }
    }

    private func choose(_ path:String) {
        let picker = scriptPanel()
        picker.prompt = L("选定文件")
        guard store.ask(picker.runModal) == .OK, let url = picker.url else { return }
        do {
            let file = try Script.read(url.standardizedFileURL.path)
            selected[path] = file.path
            if item.files.contains(where:{ selected[$0] == nil && (try? Script.read($0)) == nil }) {
                error = L("请也选好另一个脚本。")
                return
            }
            replacement = try ScriptRepair(item,start:selected[item.path] ?? item.path,
                stop:item.stopPath.map { selected[$0] ?? $0 },in:store.data)
        } catch {
            self.error = error is Issue && error.localizedDescription == "路径已被使用" ? L("路径已被使用") :
                L("所选文件无法按当前方式运行，请检查文件和权限。")
        }
    }
}

struct RunChecks: View {
    @EnvironmentObject var store:Store
    let item:Tool
    var body: some View {
        if let report = store.facts[item.id]?.readiness {
            let web = store.webIssue(item)
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Label(L("运行前检查"),systemImage:report.preventsLaunch || web != nil ? "exclamationmark.circle" : "stethoscope")
                    Spacer()
                    Button(L("检查详情")) { store.diagnose(item) }.buttonStyle(.plain).foregroundStyle(Color.link)
                }
                if let problem = report.problem { Text(problem).foregroundStyle(Color.warn) }
                if let web { Text(web.reason).foregroundStyle(Color.warn) }
                if let hint = report.possibleDependency { Text(hint).foregroundStyle(Color.muted) }
                if !report.hasConcerns && web == nil && !store.pending(item) && !store.busy(item) {
                    Text(L("未发现阻止运行的问题。")).foregroundStyle(Color.muted)
                }
            }.font(.callout).fixedSize(horizontal:false,vertical:true)
        }
    }
}
