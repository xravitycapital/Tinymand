import Foundation
import Darwin

public protocol HealthProbe: Sendable {
    func check(port: UInt16) -> Bool
}
/// Only ever contacts IPv4 loopback. A TCP listener does not prove service identity.
public struct LocalPort: HealthProbe {
    public init() {}
    public func check(port: UInt16) -> Bool {
        guard port > 0 else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return false }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let code = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if code == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&p, 1, 300) > 0 else { return false }
        var error: Int32 = 0, size = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 && error == 0
    }
}

public struct Completion: Sendable {
    public let status: Int32
    public let output: String
    public let signaled: Bool
}
public protocol ExecutionBackend {
    func start(_ item: Tool, action: Action, finished: @escaping @Sendable (Completion) -> Void) throws -> Process
}
public struct ManagedRunner: ExecutionBackend {
    public init() {}
    public func start(_ item: Tool, action: Action, finished: @escaping @Sendable (Completion) -> Void) throws -> Process {
        try start(item, action:action, input:nil, finished:finished)
    }
    public func start(_ item:Tool, action:Action,input:String?,result:ResultChannel? = nil,finished:@escaping @Sendable (Completion)->Void) throws -> Process {
        let scripts = try Script.verified(item)
        guard let script = scripts.first(where: { $0.path == (action == .start ? item.path : item.stopPath) }) else {
            throw Issue("未配置停止脚本。")
        }
        let process = Process(), pipe = Pipe()
        let url = URL(fileURLWithPath: script.path)
        process.executableURL = url
        process.currentDirectoryURL = url.deletingLastPathComponent()
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["PWD"] = url.deletingLastPathComponent().path
        env["TINYMAND_RESULT_FILE"] = nil
        env["TINYMAND_RESULT_DIR"] = nil
        if let result { env.merge(result.variables) { _,new in new } }
        process.environment = env
        if item.mode == .form {
            guard action == .start, let prompt = item.inputPrompt(scripts), let input else {
                throw Issue("需要先填写名称。")
            }
            let value = try prompt.validate(input)
            // Send data only through stdin. No shell command strings or interpolation.
            let stdin = Pipe()
            try stdin.fileHandleForWriting.write(contentsOf:Data((value+"\n").utf8))
            try stdin.fileHandleForWriting.close()
            process.standardInput = stdin.fileHandleForReading
            process.executableURL = URL(fileURLWithPath:prompt.interpreter)
            process.arguments = (prompt.interpreter == "/bin/zsh" ? ["-f"] : []) + [script.path]
            env["BASH_ENV"] = nil; env["ENV"] = nil
            process.environment = env
        } else {
            guard input == nil else { throw Issue("Unexpected input") }
            process.standardInput = FileHandle.nullDevice
        }
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        DispatchQueue.global(qos: .utility).async {
            // Drain without waiting forever on a descendant that inherited stdout.
            let reader = pipe.fileHandleForReading
            let fd = reader.fileDescriptor
            var output = Data(), buffer = [UInt8](repeating: 0, count: 8192)
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            var afterExit = 0
            while true {
                // A child can write and exit between a poll timeout and isRunning.
                // Only end on a timeout observed after the child was already known to have exited.
                let ready = poll(&p, 1, afterExit == 0 ? 120 : 0)
                if ready < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if ready == 0 && afterExit > 0 { break }
                if ready > 0 {
                    let n = Darwin.read(fd, &buffer, buffer.count)
                    if n < 0 && errno == EINTR { continue }
                    if n <= 0 { break }
                    output.append(contentsOf: buffer.prefix(n))
                    if output.count > 32768 { output.removeFirst(output.count - 32768) }
                }
                if !process.isRunning {
                    afterExit += 1
                    if afterExit > 32 { break }
                }
            }
            try? reader.close()
            process.waitUntilExit()
            finished(Completion(status: process.terminationStatus, output: item.mode == .form ? "" : String(decoding: output, as: UTF8.self),
                                signaled: process.terminationReason == .uncaughtSignal))
        }
        return process
    }
}

public enum TerminalBridge {
    static func quote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    /// Terminal opens a private, self-cleaning launcher, never a string typed into a user's shell.
    public static func launcher(for item: Tool, action: Action, receipt: URL? = nil, result:ResultChannel? = nil) throws -> URL {
        guard item.mode != .form else { throw Issue("需要先填写名称。") }
        let files = try Script.verified(item)
        guard let script = files.first(where: { $0.path == (action == .start ? item.path : item.stopPath) }) else {
            throw Issue("未配置停止脚本。")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Tinymand-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let wrapper = directory.appendingPathComponent("Tinymand.command")
        let tracking = receipt.map { url in
            """
            tinymand_receipt=\(quote(url.path))
            umask 077
            print -r -- "pid $$" > "$tinymand_receipt"
            TRAPEXIT() {
                local rc=$?
                print -r -- "exit $rc" > "$tinymand_receipt"
            }
            """
        } ?? ""
        let variables = result?.variables.sorted { $0.key < $1.key }.map { "export " + $0.key + "=" + quote($0.value) }.joined(separator:"\n") ?? ""
        let contents = """
        #!/bin/zsh -f
        /bin/rm -f -- "$0"
        /bin/rmdir -- \(quote(directory.path))
        \(tracking)
        cd -- \(quote(URL(fileURLWithPath: script.path).deletingLastPathComponent().path)) || exit 1
        unset TINYMAND_RESULT_FILE TINYMAND_RESULT_DIR
        \(variables)
        target=\(quote(script.path))
        actual=$(/usr/bin/shasum -a 256 < "$target") || exit 1
        [[ ! -L "$target" && "${actual%% *}" == "\(script.digest)" ]] || { print '小令 · 脚本已变更，请重新审核。'; exit 1; }
        "$target"
        exit $?
        """
        try Data(contents.utf8).write(to: wrapper, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapper.path)
        return wrapper
    }
}
