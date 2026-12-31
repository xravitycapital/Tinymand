import SwiftUI
import HubCore

extension Live {
    var tint: Color {
        switch self {
        case .working, .listening, .terminal, .process, .ready: .live
        case .failure, .degraded: .warn
        default: .muted
        }
    }
}
struct Indicator: View {
    var value: Live
    var body: some View {
        HStack(spacing:6) {
            Circle().fill(value.tint).frame(width:6,height:6)
            Text(L(value.title)).font(.system(size:11.5,weight:.medium)).lineLimit(1)
        }.foregroundStyle(value.tint).fixedSize()
    }
}
struct TerminalTask {
    var tool: Tool
    var action: Action
    var receipt: URL
    var requested = Date()
    var started = false
    var witness:ProcessWitness?
    var resultRun:ResultRun?
}
extension Store {
    func live(_ item: Tool) -> Live {
        if stopChecks[item.id] != nil || stopping.contains(item.id) || (item.localPage != nil && interrupted.contains(item.id)) { return .closing }
        if pageRequests[item.id] != nil || serviceWaits[item.id] != nil { return .working }
        if item.localPage != nil {
            if pageIssues[item.id] != nil { return .degraded }
            if let report = observations[item.id], report.listening == true {
                return item.pageReady(report) && webOwners[item.id] != nil ? .ready : .degraded
            }
        }
        if processes[item.id] != nil && item.isService && online.contains(item.id) {
            return observations[item.id]?.live ?? .listening
        }
        if processes[item.id] != nil || flows[item.id] != nil || currentStep.values.contains(item.id) { return .working }
        if item.monitorConfig != nil && processes[item.id] == nil && terminals[item.id] == nil {
            let state = observations[item.id]?.live ?? .unprobed
            if state == .unloaded && item.stopName == "暂停" { return .paused }
            return state
        }
        return Live.resolve(item:item,executing:processes[item.id] != nil,
                     terminal:terminals[item.id]?.started == true,
                     listening:probed.contains(item.id) ? online.contains(item.id) : nil,
                     last:lastRecord(item.id))
    }
    func busy(_ item: Tool) -> Bool { pageRequests[item.id] != nil || stopping.contains(item.id) || stopChecks[item.id] != nil || flows[item.id] != nil || currentStep.values.contains(item.id) || processes[item.id] != nil || terminals[item.id] != nil }
    func openTerminal(_ item: Tool, _ action: Action, resultRun:ResultRun? = nil) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TinymandReceipts",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let receipt = folder.appendingPathComponent(UUID().uuidString)
        let url = try TerminalBridge.launcher(for:item,action:action,receipt:receipt,result:resultRun?.channel)
        let app = URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app")
        terminals[item.id] = TerminalTask(tool:item,action:action,receipt:receipt,resultRun:resultRun)
        if trouble?.tool == item.id { trouble = nil }
        follow(starting:action == .start ? item : nil)
        NSWorkspace.shared.open([url],withApplicationAt:app,configuration:.init()) { _,error in
            Task { @MainActor in
                guard self.terminals[item.id]?.receipt == receipt else { return }
                if let error {
                    self.endResult(resultRun)
                    self.pageRequests[item.id] = nil
                    self.terminals[item.id] = nil
                    self.log(Record(tool:item,action:action,result:"终端打开失败",output:error.localizedDescription,failed:true))
                } else if self.terminals[item.id] != nil {
                    self.mark(item,action)
                    self.log(Record(tool:item,action:action,result:"已交给终端"))
                    self.pollTerminals()
                }
            }
        }
    }
    func pollTerminals() {
        for (id,task) in terminals {
            let parts = (try? String(contentsOf:task.receipt,encoding:.utf8))?.split(whereSeparator:\.isWhitespace) ?? []
            var result = "终端状态未知", failed = false
            if parts.count == 2, let number = Int32(parts[1]) {
                if parts[0] == "exit" {
                    // Control-C, a closed window or a stop script ended it. That is the user's doing, not a fault.
                    let ended = [129,130,143].contains(number)
                    result = number == 0 ? "执行成功" : ended ? "已取消" : L("退出码 %@", "\(number)")
                    failed = number != 0 && !ended
                } else if parts[0] == "pid", number > 0, Darwin.kill(number,0) == 0 {
                    if !task.started {
                        terminals[id]?.started = true
                        terminals[id]?.witness = ProcessWitness(number)
                    }
                    continue
                }
            } else if Date().timeIntervalSince(task.requested) < 30 { continue }
            terminals[id] = nil
            if task.action == .start && result != "执行成功" { pageRequests[id] = nil }
            let file = finishResult(task.resultRun,success:result == "执行成功")
            try? FileManager.default.removeItem(at:task.receipt)
            if let launch = runStarts[id],let i = data.history.firstIndex(where:{ $0.id == launch.id && $0.result == "已交给终端" }) { data.history.remove(at:i) }
            log(Record(tool:task.tool,action:task.action,result:result,failed:failed),file:file)
            if task.action == .stop && result == "执行成功" { verifyStopped(task.tool) }
        }
    }
    func remoteAction(_ item: Tool) {
        if item.isArchived { show(item); return }
        if control(item) == .diagnose || item.isService || busy(item) { useControl(item); return }
        if pending(item) { bring(item); review(item); return }
        if processes[item.id] != nil || flows[item.id] != nil { cancel(item); return }
        if terminals[item.id] != nil {
            alert(L("终端中正在执行"),L("在相应的终端窗口查看进度或按 Control+C 中断。")); return
        }
        if online.contains(item.id) {
            if item.stopPath != nil { perform(item,action:.stop) }
            else { show(item) }
            return
        }
        perform(item)
    }
    func actionTitle(_ item: Tool) -> String {
        let intent = control(item)
        if serviceWaits[item.id] != nil { return L("等待就绪…") }
        if pageRequests[item.id] != nil { return L("正在准备…") }
        if shouldReview(item,intent:intent) { return item.reviewTitle }
        if intent == .diagnose || item.isService || busy(item) { return intent.label }
        if pending(item) { return item.reviewTitle }
        if processes[item.id] != nil || flows[item.id] != nil { return L("中断进程") }
        if terminals[item.id] != nil { return L("终端运行中") }
        if online.contains(item.id) { return item.stopPath != nil ? L("停止服务") : L("查看服务") }
        return item.isService ? L("启动服务") : item.runTitle
    }
}
