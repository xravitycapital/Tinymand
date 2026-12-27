import Foundation

public struct Monitor: Codable, Equatable, Sendable {
    public var label: String?
    public var httpPath: String?
    public init(label: String? = nil, httpPath: String? = nil) {
        self.label = label; self.httpPath = httpPath
    }
    public func validate(port: UInt16?) throws {
        if let label {
            guard label.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,199}\z"#,options:.regularExpression) != nil else {
                throw Issue("Invalid launchd label")
            }
        }
        if let httpPath {
            guard (port ?? 0) > 0, httpPath.range(of:#"^/[a-zA-Z0-9._~/-]{0,199}\z"#,options:.regularExpression) != nil,
                  !httpPath.contains("//"), !httpPath.contains("..") else { throw Issue("Enter a local port and a path such as /health") }
        }
    }
}

public enum JobState: Equatable, Sendable {
    case running, waiting, missing, unknown
    public static func parse(_ output: String, code: Int32) -> JobState {
        if code != 0 { return output.contains("Could not find service") || output.contains("Could not find specified service") ? .missing : .unknown }
        guard let state = output.split(separator:"\n").map({ $0.trimmingCharacters(in:.whitespaces) })
            .first(where:{ $0.hasPrefix("state = ") }) else { return .unknown }
        return state == "state = running" ? .running : .waiting
    }
    static func inspect(_ label: String) -> JobState {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/bin/launchctl")
        process.arguments = ["print","gui/\(getuid())/" + label]
        process.standardOutput = pipe; process.standardError = pipe
        do { try process.run() } catch { return .unknown }
        DispatchQueue.global().asyncAfter(deadline:.now()+2) { if process.isRunning { process.terminate() } }
        let response = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(String(decoding:response,as:UTF8.self), code:process.terminationStatus)
    }
}

/// Asks a service on this Mac for one page and reads only the status line. It connects to 127.0.0.1 and nowhere else,
/// follows no redirect, answers no sign-in, sends no cookie and ignores proxies.
struct LocalPage {
    static func status(port: UInt16, path: String, limit: TimeInterval = 1.5) -> Int? {
        let fd = socket(AF_INET,SOCK_STREAM,0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var on: Int32 = 1
        guard fcntl(fd,F_SETFL,O_NONBLOCK) == 0, setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&on,socklen_t(MemoryLayout<Int32>.size)) == 0 else { return nil }
        let end = Date().addingTimeInterval(limit)
        func ready(_ event: Int32) -> Bool {
            var p = pollfd(fd:fd,events:Int16(event),revents:0)
            while true {
                let left = Int32(max(0,end.timeIntervalSinceNow*1000)), n = poll(&p,1,left)
                if n < 0 && errno == EINTR { continue }
                return n > 0
            }
        }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET); address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let code = withUnsafePointer(to:&address) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) { connect(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard code == 0 || errno == EINPROGRESS, ready(POLLOUT) else { return nil }
        var request = Array("GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nUser-Agent: Tinymand\r\nAccept: */*\r\nConnection: close\r\n\r\n".utf8)[...]
        while !request.isEmpty {
            guard ready(POLLOUT) else { return nil }
            let n = request.withUnsafeBytes { Darwin.write(fd,$0.baseAddress,$0.count) }
            if n > 0 { request = request.dropFirst(n) } else if errno != EAGAIN && errno != EINTR { return nil }
        }
        var answer = [UInt8](), buffer = [UInt8](repeating:0,count:1024)
        // Interim answers such as 100 are skipped. A longer head than this is not a normal page.
        while answer.count < 16_384, ready(POLLIN) {
            let n = Darwin.read(fd,&buffer,buffer.count)
            if n < 0 && (errno == EAGAIN || errno == EINTR) { continue }
            if n <= 0 { break }
            answer += buffer.prefix(n)
            while let line = answer.firstIndex(of:10) {
                guard let status = parse(answer[..<line]) else { return nil }
                if status >= 200 { return status }
                guard let blank = answer.firstRange(of:[13,10,13,10]) else { break }
                answer.removeSubrange(..<blank.upperBound)
            }
        }
        return nil
    }
    private static func parse(_ line: ArraySlice<UInt8>) -> Int? {
        let parts = String(decoding:line,as:UTF8.self).split(separator:" ",maxSplits:2).map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
        guard parts.count >= 2, parts[0].hasPrefix("HTTP/1."), parts[1].count == 3, let code = Int(parts[1]), (100...599).contains(code) else { return nil }
        return code
    }
}
public struct Observation: Equatable, Sendable {
    public let listening: Bool?
    public let job: JobState?
    public let status: Int?
    public let requestedHTTP: Bool
    public init(listening: Bool? = nil,job: JobState? = nil,status: Int? = nil,requestedHTTP: Bool = false) {
        self.listening = listening; self.job = job; self.status = status; self.requestedHTTP = requestedHTTP
    }
    public var live: Live {
        if job == .missing || job == .waiting {
            if listening == true { return .degraded }
            return job == .missing ? .unloaded : .waiting
        }
        if requestedHTTP {
            if let status, (200...299).contains(status) { return job == .unknown ? .unknown : .ready }
            if job == .running || listening == true { return .degraded }
            return .offline
        }
        if job == .running { return listening == false ? .degraded : .process }
        if let listening { return listening ? .listening : .offline }
        return .unknown
    }
    public var hasEvidence: Bool { job == .running || listening == true }
}
public struct ServiceMonitor: Sendable {
    public init() {}
    /// Waits on another queue, so a slow service does not hold up the rest of the app.
    public func inspect(port: UInt16?, monitor: Monitor?) async -> Observation {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos:.utility).async { done.resume(returning:look(port,monitor)) }
        }
    }
    private func look(_ port: UInt16?, _ monitor: Monitor?) -> Observation {
        do { try monitor?.validate(port:port) } catch { return Observation() }
        let job = monitor?.label.map(JobState.inspect)
        let listening = port.map { LocalPort().check(port:$0) }
        guard let port, let path = monitor?.httpPath else { return Observation(listening:listening,job:job) }
        guard listening == true else { return Observation(listening:listening,job:job,requestedHTTP:true) }
        return Observation(listening:listening,job:job,status:LocalPage.status(port:port,path:path),requestedHTTP:true)
    }
}
