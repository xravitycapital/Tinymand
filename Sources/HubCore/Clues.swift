import Foundation

/// What the file itself can tell, without any conversation. Reads text only and never runs it.
public struct Clue: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case page = "打开网页 %@", file = "打开 %@", python = "运行 Python 程序 %@", node = "启动网页项目"
        case script = "运行另一个脚本 %@", assistant = "打开命令行助手 %@", model = "启动本机 AI 模型"
        case container = "启动 Docker 容器", network = "检测网络连接", update = "从 Git 更新代码"
        case install = "安装或更新依赖", copy = "复制或同步文件", start = "启动后台服务", stop = "关闭正在运行的程序", input = "先请你输入内容"
    }
    public let kind: Kind
    public let value: String?
    public init(_ kind: Kind, _ value: String? = nil) { self.kind = kind; self.value = value }

    private static let heredoc = Pattern(#"(?<=<<)-?\s*["']?[A-Za-z_]\w*"#)
    private static let rules: [(Kind,Pattern)] = [
        (.network,#"\b(?:ping|traceroute|networkQuality|mtr|scutil --dns)\b"#),
        (.model,#"\b(?:ollama (?:serve|run)|llama-server|mlx_lm[.\w]*|vllm|lms server)\b"#),
        (.container,#"\bdocker(?:-compose| compose)?\b.*\b(?:up|run|start)\b"#),
        (.python,#"\b(?:python[\d.]*|uv run|streamlit run)["']?\s+(?:-[A-Zu]\s+)*(?:-m\s+([\w.]+)|(\S+\.py)\b)"#),
        (.node,#"\b(?:npm|pnpm|yarn|bun)\s+(?:run\s+)?(?:dev|start|preview|serve)\b|\bnpx\s+vite\b"#),
        (.assistant,#"(?:^|[;&|]\s*|\bexec\s+)(claude|codex|opencode|gemini|aider|dsh|cursor|deepseek-harness)\b"#),
        (.page,#"\bopen\b.*?["'\s](https?://[^\s"']+)"#),
        (.file,#"^\s*open\s+(?:-\w+\s+)*(\S.*)$"#),
        (.script,#"\b(?:bash|zsh|sh|source|exec)\s+(\S+\.(?:sh|command|zsh|bash))"#),
        (.start,#"\blaunchctl\s+(?:bootstrap|load|kickstart|start)\b"#),
        (.stop,#"\b(?:pkill|killall)\b|\blaunchctl\s+(?:bootout|unload|stop)\b"#),
        (.update,#"\bgit\s+(?:pull|fetch|clone)\b"#),
        (.install,#"\b(?:npm (?:install|ci)|pip[\d]* install|brew install|uv sync)\b"#),
        (.copy,#"\b(?:rsync|ditto|rclone)\b|^\s*cp\s"#),
        (.input,#"^\s*(?:IFS=\S*\s+)?read\s"#)
    ].map { ($0,Pattern($1)) }
    public static func read(_ source: String) -> [Clue] {
        var result = [Clue](), fence: String?
        for raw in source.split(separator:"\n",omittingEmptySubsequences:true).prefix(2000) {
            let line = raw.trimmingCharacters(in:.whitespaces)
            // Text written into another file is not what this script does.
            if let end = fence { if line == end { fence = nil }; continue }
            if line.hasPrefix("#") || line.hasPrefix("echo ") || line.hasPrefix("printf ") { continue }
            if line.contains("<<"), let hit = heredoc.match(line), let range = Range(hit.range,in:line) {
                fence = String(line[range]).trimmingCharacters(in:CharacterSet(charactersIn:"-\"' "))
            }
            for (kind,pattern) in rules where !result.contains(where:{ $0.kind == kind }) {
                guard let match = pattern.match(line) else { continue }
                guard kind.rawValue.contains("%@") else { result.append(Clue(kind)); continue }
                guard let range = (1..<match.numberOfRanges).lazy.compactMap({ Range(match.range(at:$0),in:line) }).first else { continue }
                let found = String(line[range])
                guard kind != .file || !found.contains("://"), let value = tidy(found,page:kind == .page) else { continue }
                result.append(Clue(kind,value))
            }
        }
        // Asking for input matters least, so it goes last.
        return Array((result.filter { $0.kind != .input } + result.filter { $0.kind == .input }).prefix(4))
    }
    /// Keeps a readable name. A value that is only a variable explains nothing.
    private static func tidy(_ value: String, page: Bool) -> String? {
        var s = value.components(separatedBy:CharacterSet(charactersIn:"&;|>")).first ?? value
        s = s.trimmingCharacters(in:CharacterSet(charactersIn:"\"' ()"))
        if page { s = String(s.split(separator:"?").first ?? ""); s = s.replacingOccurrences(of:#"^https?://|/$"#,with:"",options:.regularExpression) }
        else { s = URL(fileURLWithPath:s).lastPathComponent.trimmingCharacters(in:CharacterSet(charactersIn:"\"'")) }
        return s.isEmpty || s.contains("$") || s == "." || s.count > 60 ? nil : s
    }
}
/// The folder a file lives in, and what brought it to this Mac.
public struct Place: Equatable, Sendable {
    public let folder: String
    public let project: String?
    public let bringer: String?
    public init(_ path: String, home: String = NSHomeDirectory()) {
        let url = URL(fileURLWithPath:path).deletingLastPathComponent()
        folder = url.lastPathComponent
        var heading: String?, spot = url
        for _ in 0..<3 where heading == nil && spot.path != home && spot.path.count > 1 {
            heading = Self.heading(spot.appendingPathComponent("README.md"))
            spot.deleteLastPathComponent()
        }
        project = heading
        bringer = Self.quarantine(path)
    }
    private static func heading(_ file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom:file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount:4096) else { return nil }
        let line = String(decoding:data,as:UTF8.self).split(separator:"\n").first { $0.hasPrefix("# ") }
        return line.flatMap { Excerpt.clean(String($0.dropFirst(2)),limit:50) }
    }
    /// macOS notes which app downloaded a file.
    private static func quarantine(_ path: String) -> String? {
        var buffer = [UInt8](repeating:0,count:512)
        let n = getxattr(path,"com.apple.quarantine",&buffer,buffer.count,0,XATTR_NOFOLLOW)
        guard n > 0 else { return nil }
        let parts = String(decoding:buffer.prefix(n),as:UTF8.self).split(separator:";",omittingEmptySubsequences:false)
        return parts.count > 2 && !parts[2].isEmpty ? String(parts[2]) : nil
    }
}
