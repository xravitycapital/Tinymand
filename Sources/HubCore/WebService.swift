import Foundation
import Darwin

public extension Script {
    /// Conservative hint only. A nested command can also open a page, so allow an explicit opt-out.
    var mayOpenBrowser: Bool {
        let body = source.split(separator:"\n").filter { !$0.trimmingCharacters(in:.whitespaces).hasPrefix("#") }.joined(separator:"\n")
        return body.range(of:#"(?i)(?:^|[\s;&(|])(?:/usr/bin/)?(?:open|xdg-open|sensible-browser)\s|\bwebbrowser\b|\bopen\s+location\b|--open\b|\bopenURL\b"#,options:.regularExpression) != nil
    }
}

public extension Tool {
    func shouldOpenPage(after script:Script) -> Bool {
        localPage != nil && scriptOpensPage != true && !script.mayOpenBrowser
    }
    func pageReady(_ report:Observation) -> Bool {
        guard localPage != nil, report.listening == true,
              monitorConfig?.label == nil || report.job == .running else { return false }
        if monitorConfig?.httpPath != nil { return report.requestedHTTP && report.live == .ready }
        return true
    }
}

/// A PID alone is reusable. Keep the kernel's birth time, never persist it or use it to send a signal.
public struct ProcessWitness: Equatable, Sendable {
    public let pid: Int32
    private let seconds: Int
    private let micros: Int32

    public init?(_ pid:Int32) {
        guard let info = Self.info(pid) else { return nil }
        self.pid = pid
        seconds = info.kp_proc.p_starttime.tv_sec
        micros = info.kp_proc.p_starttime.tv_usec
    }
    private static func info(_ pid:Int32) -> kinfo_proc? {
        guard pid > 1 else { return nil }
        var keys: [Int32] = [CTL_KERN,KERN_PROC,KERN_PROC_PID,pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&keys,4,&info,&size,nil,0) == 0, size > 0,
              info.kp_proc.p_pid == pid, info.kp_eproc.e_ucred.cr_uid == getuid() else { return nil }
        return info
    }

    private func descends(from root:Self) -> Bool {
        var cursor = self
        for _ in 0..<32 {
            guard let info = Self.info(cursor.pid), Self(cursor.pid) == cursor else { return false }
            if cursor == root { return true }
            guard let parent = Self(info.kp_eproc.e_ppid) else { return false }
            cursor = parent
        }
        return false
    }

    public static func listener(port:UInt16) -> Self? {
        guard port > 0, let list = try? VerifiedService.query("/usr/sbin/lsof",
            ["-nP","-a","-i4TCP:\(port)","-sTCP:LISTEN","-Fpn"]) else { return nil }
        let lines = list.split(separator:"\n")
        let pids = lines.filter { $0.first == "p" }.compactMap { Int32($0.dropFirst()) }
        guard pids.count == 1, let pid = pids.first, pid != getpid(),
              lines.contains("n127.0.0.1:\(port)") || lines.contains("n*:\(port)") else { return nil }
        return Self(pid)
    }

    public func belongs(to item:Tool, root:Self?, previous:Self?) -> Bool {
        if let previous { return self == previous }
        if let root, descends(from:root) { return true }
        if item.stopIdentity != nil, let service = try? VerifiedService.inspect(item), service.listener == pid { return true }
        if let label = item.monitorConfig?.label, (try? item.monitorConfig?.validate(port:item.port)) != nil,
           let text = try? VerifiedService.query("/bin/launchctl",["print","gui/\(getuid())/" + label]),
           let row = text.split(separator:"\n").first(where:{ $0.hasPrefix("\tpid = ") }),
           let job = Int32(row.dropFirst(7)), let witness = Self(job) { return descends(from:witness) }
        return false
    }
}

/// Check ownership before any GET. Recheck it after a slow HTTP response.
public struct WebProbe: Sendable {
    public let report: Observation
    public let owner: ProcessWitness?
    public init(report:Observation,owner:ProcessWitness?) { self.report = report; self.owner = owner }

    public static func inspect(_ item:Tool, root:ProcessWitness?, previous:ProcessWitness?) async -> Self {
        let monitor = item.monitorConfig
        let basic = await ServiceMonitor().inspect(port:item.port,monitor:Monitor(label:monitor?.label))
        let unresolved = Self(report:Observation(listening:basic.listening,job:basic.job,
            requestedHTTP:monitor?.httpPath != nil),owner:nil)
        guard let port = item.port, item.localPage != nil, basic.listening == true,
              let owner = ProcessWitness.listener(port:port), owner.belongs(to:item,root:root,previous:previous) else { return unresolved }
        guard monitor?.httpPath != nil else { return Self(report:basic,owner:owner) }
        let full = await ServiceMonitor().inspect(port:port,monitor:monitor)
        guard ProcessWitness.listener(port:port) == owner else { return unresolved }
        return Self(report:full,owner:owner)
    }
}
