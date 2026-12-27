import SwiftUI
import HubCore

struct PageRequest {
    let token = UUID()
    let tool: Tool
    let deadline: Date
    let open: Bool
    let launching: Bool

    func stillApplies(_ item:Tool) -> Bool {
        item.id == tool.id && !item.isArchived && item.localPage == tool.localPage &&
        item.monitorConfig == tool.monitorConfig && item.mode == tool.mode && item.files == tool.files &&
        item.approved == tool.approved && item.scriptOpensPage == tool.scriptOpensPage
    }
}

enum PageIssue: Equatable {
    case conflict, unknownOwner, timeout, unhealthy, unavailable, browser
    var reason:String {
        switch self {
        case .conflict: L("端口已被占用。请先核对端口和正在运行的工具，小令没有重复启动。")
        case .unknownOwner: L("无法确认端口属于这个工具。请回到原来的窗口核对，小令不会打开或关闭它。")
        case .timeout: L("等了 60 秒，网页仍未就绪。服务可能还在启动，请稍后刷新状态。")
        case .unhealthy: L("网页尚未通过健康检查。请稍后刷新状态，或核对服务设置。")
        case .unavailable: L("服务状态已变化。请刷新状态后再操作。")
        case .browser: L("无法打开网页，请检查默认浏览器。")
        }
    }
}

extension Store {
    func webIntent(_ item:Tool) -> ControlIntent {
        let id = item.id
        if pageRequests[id] != nil || interrupted.contains(id) || stopping.contains(id) || stopChecks[id] != nil || halting.contains(id) { return .wait }
        if pending(item) { return .start }
        if pageIssues[id] != nil { return .diagnose }
        if let observation = observations[id], observation.hasEvidence {
            return item.pageReady(observation) && webOwners[id] != nil ? .openPage : .diagnose
        }
        if processes[id] != nil || terminals[id] != nil { return .diagnose }
        if item.monitorConfig?.label != nil && (observations[id]?.job == .unknown || observations[id]?.job == nil) {
            return checking ? .wait : .diagnose
        }
        return .startPage
    }

    func webIssue(_ item:Tool) -> PageIssue? {
        guard item.localPage != nil else { return nil }
        if let issue = pageIssues[item.id] { return issue }
        guard webIntent(item) == .diagnose else { return nil }
        if observations[item.id]?.listening == true && webOwners[item.id] == nil { return .unknownOwner }
        return item.monitorConfig?.httpPath == nil ? .unavailable : .unhealthy
    }

    func resetWeb(_ id:UUID) {
        pageRequests[id] = nil
        webOwners[id] = nil
        pageIssues[id] = nil
    }

    func failPage(_ item:Tool, _ issue:PageIssue) {
        pageRequests[item.id] = nil
        pageIssues[item.id] = issue
        tell(item.displayKey + " · " + issue.reason,seconds:10)
    }

    func canStartPage(_ item:Tool) -> Bool {
        guard let port = item.port, item.localPage != nil else { return false }
        if let issue = webIssue(item) { failPage(item,issue); return false }
        guard !pending(item), webIntent(item) == .startPage else { tell(L("状态已变化，请核对当前按钮。")); return false }
        guard pageRequests[item.id] == nil, !serviceWaits.keys.contains(where:{ currentRecord($0)?.port == port }), observations[item.id]?.hasEvidence != true,
              !pageRequests.values.contains(where:{ $0.tool.port == port }),
              !LocalPort().check(port:port) else {
            failPage(item,.conflict)
            return false
        }
        return true
    }

    func trackPageStart(_ item:Tool, script:Script) {
        guard item.localPage != nil else { return }
        resetWeb(item.id)
        pageRequests[item.id] = PageRequest(tool:item,deadline:Date().addingTimeInterval(60),
            open:item.shouldOpenPage(after:script),launching:true)
        follow()
    }

    /// A second click is a new request to open the page, never a request to launch another process.
    func requestPage(_ item:Tool) {
        guard currentRecord(item.id) == item, control(item) == .openPage else { return }
        pageRequests[item.id] = PageRequest(tool:item,deadline:Date().addingTimeInterval(12),open:true,launching:false)
        follow()
        if checking { refreshAgain = true } else { check() }
    }

    func expirePages(now:Date = Date()) {
        for (id,request) in pageRequests {
            guard let item = currentRecord(id),request.stillApplies(item) else { resetWeb(id); continue }
            if now >= request.deadline { failPage(item,request.launching ? .timeout : .unavailable) }
        }
    }

    func acceptWebProbe(_ item:Tool, _ probe:WebProbe, token:UUID?, now:Date = Date()) {
        let id = item.id
        guard currentRecord(id) == item, pageRequests[id]?.token == token else { return }
        guard !pending(item), !item.isArchived else { resetWeb(id); return }
        let request = pageRequests[id]
        if let request {
            guard request.stillApplies(item) else { resetWeb(id); return }
            guard now < request.deadline else { failPage(item,request.launching ? .timeout : .unavailable); return }
        }
        let report = probe.report
        if webOwners[id] != probe.owner { webOwners[id] = probe.owner }
        if report.listening == true && probe.owner == nil {
            // The terminal wrapper may not have written its PID yet. Never accept a different listener.
            if request?.launching == true && terminals[id]?.started == false { return }
            if request != nil { failPage(item,.unknownOwner) }
            else if pageIssues[id] == nil { pageIssues[id] = .unknownOwner }
            return
        }
        guard item.pageReady(report), probe.owner != nil else {
            if request?.launching == false { failPage(item,.unavailable) }
            else if request == nil && manualRefresh { pageIssues[id] = nil }
            return
        }
        if pageIssues[id] != nil { pageIssues[id] = nil }
        guard let request else { return }
        // Consume before calling AppKit. A refresh or a re-entrant callback cannot open it twice.
        pageRequests[id] = nil
        guard request.open, !stopping.contains(id), stopChecks[id] == nil,
              let page = item.localPage else { return }
        guard (try? Script.verified(item)) != nil else { changed.insert(id); return }
        guard let owner = probe.owner, ProcessWitness(owner.pid) == owner else { failPage(item,.unavailable); return }
        if !openWebPage(page) { failPage(item,.browser) }
    }

    func canOfferClose(_ item:Tool) -> Bool {
        guard item.localPage != nil, !pending(item), serviceWaits[item.id] == nil, pageRequests[item.id] == nil,
              !interrupted.contains(item.id), !stopping.contains(item.id), stopChecks[item.id] == nil, !halting.contains(item.id) else { return false }
        return processes[item.id]?.isRunning == true || webOwners[item.id] != nil || terminals[item.id] != nil
    }

    func webCloseTitle(_ item:Tool) -> String {
        if processes[item.id] == nil && item.stopIdentity == nil && (item.stopPath == nil || terminals[item.id] != nil) {
            return L("关闭帮助")
        }
        return processes[item.id] == nil && item.stopName == "暂停" ? L("暂停") : L("关闭")
    }

    func closeWeb(_ rendered:Tool) {
        guard let item = currentRecord(rendered.id), rendered == item, canOfferClose(item),
              (try? Script.verified(item)) != nil else { tell(L("状态已变化，请核对当前按钮。")); return }
        if let child = processes[item.id], child.isRunning {
            guard confirm(L("关闭「%@」？",item.displayKey),L("只向小令启动的当前进程发送终止信号，子进程和独立服务可能继续运行。"),L("关闭服务")),
                  processes[item.id] === child, child.isRunning, currentRecord(item.id) == item else { return }
            interrupt(item)
        } else if item.stopIdentity != nil && item.stopPath == nil && webOwners[item.id] != nil {
            closeIdentified(item)
        } else if item.stopPath != nil && terminals[item.id] == nil && webOwners[item.id] != nil {
            perform(item,action:.stop)
        } else { explainStop(item) }
    }
}
