import SwiftUI
import HubCore
import UniformTypeIdentifiers

extension ActionKind {
    var caption: String {
        switch self {
        case .script: L("脚本")
        case .application: L("应用")
        case .document: L("文件或文件夹")
        case .workflow: L("工作流")
        }
    }
}
extension Tool {
    var reviewTitle: String { L("先确认") }
    var runIcon: String { isScript || isWorkflow ? "play.fill" : "arrow.up.right" }
    var runTitle: String { mode == .form ? L("填写名称") : isService ? L("启动") : isWorkflow || isScript ? L("运行") : L("打开") }
}
@MainActor func targetPanel(_ kind: ActionKind) -> NSOpenPanel {
    if kind == .script { return scriptPanel() }
    let p = NSOpenPanel()
    if kind == .application {
        p.allowedContentTypes = [.applicationBundle]
        p.directoryURL = URL(fileURLWithPath:"/Applications")
    }
    p.canChooseDirectories = kind == .document
    return p
}
extension Store {
    func saveFlow(_ tool: Tool) {
        do {
            _ = try data.plan(for:tool)
            var update = tool
            update.approved = [:]
            if data.items.contains(where:{ $0.id == tool.id }) { put(update) }
            else { data.insert([update],manual:true); save() }
            sheet = nil; refreshFacts(); show(update)
        } catch { alert(L("无法保存"),error.localizedDescription) }
    }
    @discardableResult func acceptTarget(_ tool: Tool,token: String,acceptSpace:Bool = true) -> Bool {
        do {
            guard try data.reviewToken(for:tool) == token, data.items.contains(tool) else { throw Issue("Target changed. Review again.") }
            var updated = tool
            updated.approved = [tool.path:token]
            var next = data
            guard let i = next.items.firstIndex(of:tool) else { return false }
            next.items[i] = updated
            try next.placeReviewed(tool.id,acceptSuggestion:acceptSpace)
            guard commitSpaces(next) else { return false }
            changed.remove(tool.id)
            return true
        } catch { alert(L("暂时无法确认"),error.localizedDescription); return false }
    }
    private func openTarget(_ item: Tool) async throws {
        try item.validateTrust()
        let url = URL(fileURLWithPath:item.path)
        if item.kind == .application {
            _ = try await NSWorkspace.shared.openApplication(at:url, configuration:.init())
        } else {
            guard item.kind == .document,NSWorkspace.shared.open(url) else { throw Issue("Unable to open document") }
        }
    }
    func startAction(_ item:Tool,askWorkflow:((String)->Bool)? = nil) {
        guard !busy(item) else { return }
        do {
            guard try item.approved[item.path] == data.reviewToken(for:item) else { throw Issue("Review required") }
            let steps = item.isWorkflow ? try data.plan(for:item) : [item]
            if item.isWorkflow {
                let summary = steps.enumerated().map { index,step in
                    let hint = step.isService ? " · " + L("启动或复用并等待就绪") : ""
                    return "\(index+1).  " + step.title + hint + "\n" + compactPath(step.path)
                }.joined(separator:"\n")
                guard (askWorkflow?(summary) ?? confirm(L("按顺序执行工作流？"),summary,L("运行"))) else { return }
            }
            guard !busy(item), data.items.contains(item) else { return }
            if item.isWorkflow { mark(item) }
            flows[item.id] = Task { @MainActor in
                defer { flows[item.id] = nil; currentStep[item.id] = nil; check() }
                do {
                    for step in steps {
                        try Task.checkCancellation()
                        guard data.items.contains(step),data.items.contains(item),
                              !item.isWorkflow || step.isService || !busy(step) else { throw Issue("Step changed or busy · " + step.title) }
                        currentStep[item.id] = step.id
                        if step.isScript && step.isService {
                            try await ensureService(step,for:item)
                        } else if step.isScript {
                            let inspected = try Script.verified(step)
                            if !inspected[0].risks.isEmpty {
                                guard confirm(L("确认执行此步骤？"),step.path + "\n" + inspected[0].risks.map { L($0) }.joined(separator:" · "),L("继续执行")) else {
                                    throw CancellationError()
                                }
                            }
                            try Task.checkCancellation()
                            let resultRun = beginResult(step)
                            let outcome: Completion = try await withCheckedThrowingContinuation { continuation in
                                do {
                                    self.processes[step.id] = try ManagedRunner().start(step,action:.start,input:nil,result:resultRun?.channel) {
                                        continuation.resume(returning:$0)
                                    }
                                    self.mark(step)
                                } catch { self.endResult(resultRun); continuation.resume(throwing:error) }
                            }
                            processes[step.id] = nil
                            let ok = outcome.status == 0 && !outcome.signaled && !Task.isCancelled
                            let file = finishResult(resultRun,success:ok)
                            let status = Task.isCancelled ? "已取消" : ok ? "执行成功" : L("退出码 %@",String(outcome.status))
                            log(Record(tool:step,action:.start,result:status,output:outcome.output,failed:!ok && !Task.isCancelled),file:file)
                            try Task.checkCancellation()
                            if !ok { throw Issue("Step failed · " + step.title) }
                        } else {
                            try await openTarget(step)
                            mark(step)
                            if item.isWorkflow { log(Record(tool:step,action:.start,result:"已打开")) }
                        }
                    }
                    try Task.checkCancellation()
                    log(Record(tool:item,action:.start,result:item.isWorkflow ? "执行成功" : "已打开"))
                } catch {
                    let reason = error is CancellationError ? L("已取消") : L(error.localizedDescription)
                    log(Record(tool:item,action:.start,result:error is CancellationError ? "已取消" : "未完成",output:reason,failed:!(error is CancellationError)))
                    if !(error is CancellationError) { tell(L("未完成") + " · " + reason,seconds:12) }
                }
            }
        } catch { changed.insert(item.id); alert(L("请重新确认"),error.localizedDescription) }
    }
    func exportLayout(favorites: Bool) {
        do {
            let layout = try HubCore.Layout(data,onlyFavorites:favorites)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]; panel.nameFieldStringValue = L("小令") + ".layout.json"
            panel.message = L("保留名称、分组、顺序和外观。分享前请检查名称是否含个人信息。")
            if panel.runModal() == .OK, let url = panel.url {
                try layout.write(to:url); status = L("布局已导出")
            }
        } catch { alert(L("导出失败"),error.localizedDescription) }
    }
    func loadFile(manifest: Bool) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if manifest {
                let items = try Manifest.read(url).validate()
                let summary = items.prefix(8).map { $0.title + " · " + compactPath($0.path) }.joined(separator:"\n")
                guard confirm(L("把这些工具加进来？"),String(items.count) + "\n" + summary,L("添加")) else { return }
                let n = data.insert(items)
                save(); refreshFacts(); navigate(.pending)
                status = L("新增 %@ 个工具", "\(n)")
            } else { sheet = .layout(try HubCore.Layout.read(url)) }
        } catch { alert(L("导入失败"),error.localizedDescription) }
    }
}
