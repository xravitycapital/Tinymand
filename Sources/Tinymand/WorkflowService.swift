import Foundation
import HubCore

/// Waiting is cancellable. Ownership is checked again on each probe. A workflow never stops a service.
@MainActor private final class LaunchState {
    var failed = false
}

extension Store {
    func ensureService(_ service:Tool,for flow:Tool) async throws {
        let id = service.id
        guard service.isService,service.canBeStep,service.isScript,
              flow.action?.steps.contains(id) == true, serviceWaits[id] == nil,
              !stopping.contains(id), stopChecks[id] == nil, !halting.contains(id),
              terminals[id] == nil, !interrupted.contains(id) else { throw Issue("服务正忙，请稍后再试。") }
        if let port = service.port {
            guard !serviceWaits.keys.contains(where:{ currentRecord($0)?.port == port }),
                  !pageRequests.contains(where:{ $0.key != id && $0.value.tool.port == port }) else { throw Issue("端口正在被另一个工具使用。") }
        }
        let scripts = try Script.verified(service)
        try service.monitorConfig?.validate(port:service.port)
        serviceWaits[id] = flow.id
        defer { serviceWaits[id] = nil }
        let deadline = ContinuousClock.now.advanced(by:.milliseconds(Int64(serviceTimeout*1000)))
        let state = LaunchState()
        var started = processes[id] != nil || pageRequests[id] != nil
        var previous = webOwners[id]
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            guard !state.failed, currentRecord(id) == service,currentRecord(flow.id) == flow else { throw Issue("服务启动失败或步骤已变化。") }
            let root = processes[id].flatMap { $0.isRunning ? ProcessWitness($0.processIdentifier) : nil }
            let probe = await WebProbe.inspect(service,root:root,previous:previous)
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { break }
            guard !state.failed, currentRecord(id) == service,currentRecord(flow.id) == flow else { throw Issue("服务启动失败或步骤已变化。") }
            let info = probe.report
            if info.job == .unknown { throw Issue("无法确认系统服务状态。") }
            if info.listening == true && probe.owner == nil { throw Issue("无法确认端口归属，已停止工作流。") }
            if let owner = probe.owner { previous = owner }
            let jobOK = service.monitorConfig?.label == nil || info.job == .running
            let portOK = service.port == nil || (info.listening == true && probe.owner != nil)
            let httpOK = service.monitorConfig?.httpPath == nil || (info.requestedHTTP && info.live == .ready)
            if jobOK && portOK && httpOK {
                _ = try Script.verified(service)
                if let owner = probe.owner { webOwners[id] = owner }
                observations[id] = info; probed.insert(id); online.insert(id)
                pageIssues[id] = nil
                return
            }
            if info.hasEvidence { started = true }
            if !started {
                guard !pending(service), processes[id] == nil, pageRequests[id] == nil else { throw Issue("服务正忙，请稍后再试。") }
                if let script = scripts.first, !script.risks.isEmpty {
                    guard confirm(L("确认执行此步骤？"),script.path+"\n"+script.risks.map { L($0) }.joined(separator:" · "),L("继续执行")) else { throw CancellationError() }
                }
                try Task.checkCancellation()
                guard currentRecord(id) == service,currentRecord(flow.id) == flow, processes[id] == nil,
                      service.port.map({ LocalPort().check(port:$0) }) != true else { throw Issue("服务状态已变化。请刷新状态后再操作。") }
                started = true
                previous = nil
                webOwners[id] = nil
                processes[id] = try ManagedRunner().start(service,action:.start) { outcome in
                    Task { @MainActor in
                        let cancelled = self.interrupted.remove(id) != nil
                        state.failed = outcome.signaled || outcome.status != 0 || cancelled
                        self.processes[id] = nil
                        let result = cancelled ? "已取消" : state.failed ? L("退出码 %@",String(outcome.status)) : "执行成功"
                        self.log(Record(tool:service,action:.start,result:result,output:outcome.output,failed:state.failed && !cancelled))
                        if cancelled { self.verifyStopped(service) } else { self.check() }
                    }
                }
                mark(service)
            }
            try await Task.sleep(for:.milliseconds(400))
        }
        throw Issue("等待服务就绪超时，已停止后续步骤。")
    }
}
