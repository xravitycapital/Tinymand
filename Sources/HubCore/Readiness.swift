import Foundation

/// Advice only. Check the local runtime without evaluating script text.
public struct Readiness: Equatable,Sendable {
    public var missing:[String] = []
    public var risks:Set<String> = []
    public var blocked = false
    public var missingFiles:Bool = false
    public var missingInterpreter = false
    public var preventsLaunch:Bool { blocked || missingFiles || missingInterpreter }
    public var hasConcerns:Bool { preventsLaunch || !missing.isEmpty }
    public init() {}
    public static func inspect(_ tool:Tool) -> Readiness {
        var report = Readiness()
        guard tool.isScript else { return report }
        for path in tool.files {
            guard let script = try? Script.read(path) else { report.missingFiles = true; continue }
            report.risks.formUnion(script.risks)
            if !script.executable && tool.mode != .form { report.blocked = true }
            let lines = script.source.split(separator:"\n").prefix(1500).map { $0.trimmingCharacters(in:.whitespaces) }
            if let start = lines.first, start.hasPrefix("#!") {
                let header = start.dropFirst(2).split(whereSeparator:\.isWhitespace)
                if let interpreter = header.first, interpreter.hasPrefix("/"), !FileManager.default.isExecutableFile(atPath:String(interpreter)) {
                    report.missingInterpreter = true
                    report.missing.append(URL(fileURLWithPath:String(interpreter)).lastPathComponent)
                }
                if header.first == "/usr/bin/env", let cmd = header.dropFirst().first, !cmd.hasPrefix("-"), ToolKit.needsInstall(String(cmd)) {
                    report.missing.append(String(cmd))
                }
            }
            let common:Set<String> = ["node","npm","python3","uv","pnpm","yarn","ruby","ffmpeg","docker","git","brew","ollama","bun","deno"]
            for line in lines where !line.hasPrefix("#") {
                var words = line.split(whereSeparator:\.isWhitespace)
                if words.first == "exec" { words.removeFirst() }
                guard let first = words.first else { continue }
                let raw = String(first), name = URL(fileURLWithPath:raw).lastPathComponent
                guard common.contains(name) else { continue }
                if raw.hasPrefix("/") ? !FileManager.default.isExecutableFile(atPath:raw) : (raw == name && ToolKit.needsInstall(name)) {
                    report.missing.append(name)
                }
            }
        }
        report.missing = Array(Set(report.missing)).sorted()
        return report
    }
}

public extension Tool {
    /// Explicitly configured loopback page, never an arbitrary URL scraped from a log.
    var localPage:URL? {
        guard isScript,let port,let route = pagePath,
              (try? Monitor(httpPath:route).validate(port:port)) != nil else { return nil }
        return URL(string:"http://127.0.0.1:\(port)\(route)")
    }
}
