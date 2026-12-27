import Foundation
import Darwin

/// Local, per-tool policy. Never accepted from registrations or portable layouts.
public struct StopIdentity: Codable, Equatable, Sendable {
    public let programs: [String]
    public let arguments: [String]
    public let parentArguments: String?
    public init(programs: [String], arguments: [String], parentArguments: String? = nil) {
        self.programs = programs
        self.arguments = arguments
        self.parentArguments = parentArguments
    }
    public func matches(_ command: String, parent: Bool = false) -> Bool {
        let choices = parent ? [parentArguments].compactMap { $0 } : arguments
        return choices.contains { args in
            guard !args.isEmpty, command.hasSuffix(" " + args), !command.contains("\n") else { return false }
            let path = String(command.dropLast(args.count+1))
            return path.hasPrefix("/") && programs.contains(URL(fileURLWithPath:path).lastPathComponent)
        }
    }
}

public struct VerifiedService: Equatable, Sendable {
    public let pid: Int32
    let start: String
    let listener: Int32
    let command: String
    static func query(_ path: String,_ args:[String]) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:path)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        p.environment = ["LC_ALL":"C","PATH":"/usr/bin:/bin:/usr/sbin:/sbin"]
        try p.run()
        DispatchQueue.global().asyncAfter(deadline:.now()+3) { if p.isRunning { p.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Issue("Cannot confirm service") }
        return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private static func field(_ name: String, pid:Int32) throws -> String {
        try query("/bin/ps",["-ww","-p",String(pid),"-o",name+"="])
    }
    private static func checkDirectory(_ pid:Int32,_ directory:String) throws {
        guard pid > 1, pid != getpid(), try field("uid",pid:pid) == String(getuid()) else { throw Issue("Wrong owner") }
        let data = try query("/usr/sbin/lsof",["-nP","-a","-p",String(pid),"-d","cwd","-Fn"])
        guard let line = data.split(separator:"\n").first(where:{ $0.first == "n" }) else { throw Issue("No working directory") }
        let reported = String(line.dropFirst())
        var a = stat(), b = stat()
        guard reported.hasPrefix("/"),stat(reported,&a) == 0,stat(directory,&b) == 0,
              a.st_dev == b.st_dev,a.st_ino == b.st_ino else { throw Issue("Wrong project") }
    }
    public static func inspect(_ tool: Tool) throws -> VerifiedService {
        guard tool.isScript,tool.stopPath == nil, let port = tool.port,port > 0,
              let rule = tool.stopIdentity else { throw Issue("No shutdown rule") }
        let owners = try query("/usr/sbin/lsof",["-nP","-a","-u",String(getuid()),"-iTCP:"+String(port),"-sTCP:LISTEN","-Fpn"])
        let rows = owners.split(separator:"\n")
        let ids = rows.filter { $0.first == "p" }.compactMap { Int32($0.dropFirst()) }
        guard ids.count == 1,let listener = ids.first,rows.contains(Substring("n127.0.0.1:"+String(port))) else { throw Issue("No unique local service") }
        let dir = URL(fileURLWithPath:tool.path).deletingLastPathComponent().resolvingSymlinksInPath().path
        try checkDirectory(listener,dir)
        let cmd = try field("command",pid:listener)
        guard rule.matches(cmd) else { throw Issue("Unexpected command") }
        var target = listener
        if rule.parentArguments != nil {
            guard let parent = Int32(try field("ppid",pid:listener)) else { throw Issue("No parent") }
            try checkDirectory(parent,dir)
            guard try rule.matches(field("command",pid:parent),parent:true) else { throw Issue("Unexpected parent") }
            target = parent
        }
        return VerifiedService(pid:target,start:try field("lstart",pid:target),listener:listener,command:cmd)
    }
    /// Some background jobs inherit SIG_IGN for Ctrl+C. Choose one supported
    /// request before sending anything. Never escalate, retry, or send SIGKILL.
    public func exitSignal() throws -> Int32 {
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var count = MemoryLayout<kinfo_proc>.size
        guard sysctl(&query,4,&info,&count,nil,0) == 0, count > 0,
              info.kp_proc.p_pid == pid else { throw Issue("Cannot confirm process") }
        let ignored = info.kp_proc.p_sigignore
        if ignored & (1 << (SIGINT-1)) == 0 { return SIGINT }
        if ignored & (1 << (SIGTERM-1)) == 0 { return SIGTERM }
        throw Issue("No supported shutdown signal")
    }
    /// Only after the named service was confirmed by the user.

    public func interrupt(_ tool: Tool) throws {
        guard try Self.inspect(tool) == self, Darwin.kill(pid,try exitSignal()) == 0 else { throw Issue("Service changed") }
    }
}

public enum ControlIntent: Equatable {
    case start, pause, stop, interrupt, guidance, wait, run, startPage, openPage, diagnose
    public static func resolve(_ tool: Tool, active:Bool, managed:Bool, terminal:Bool, stopping:Bool) -> Self {
        if stopping { return .wait }
        if active && tool.stopIdentity != nil && tool.stopPath == nil { return .stop }
        if managed { return .interrupt }
        if terminal { return .guidance }
        if active && tool.stopPath != nil { return tool.stopName == "暂停" ? .pause : .stop }
        if active { return .guidance }
        return tool.isService ? .start : .run
    }
}
