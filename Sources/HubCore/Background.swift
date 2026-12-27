import Foundation

/// Where a script came from, as found in local assistant records. Kept apart from links the user made by hand.
public struct Background: Codable, Equatable, Sendable {
    public enum Evidence: String, Codable, CaseIterable, Sendable {
        /// The conversation wrote this file.
        case created
        /// The conversation changed it later. Its first author was not found.
        case changed
        /// The file appeared while the conversation was talking about it.
        case mentioned
        /// The file appeared in the conversation's own folder while it was active.
        case nearby
        /// The user linked the conversation.
        case linked
        /// Every readable record was checked without a match.
        case none
    }
    public var source: String
    public var thread: String
    public var title: String
    /// Short excerpts. Never the whole conversation.
    public var ask: String?
    public var told: String?
    public var date: Date?
    public var evidence: Evidence
    public var checked: Date
    public init(source: String = "", thread: String = "", title: String = "", ask: String? = nil, told: String? = nil,
                date: Date? = nil, evidence: Evidence, checked: Date = Date()) {
        self.source = source; self.thread = thread; self.title = title; self.ask = ask; self.told = told
        self.date = date; self.evidence = evidence; self.checked = checked
    }
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy:CodingKeys.self)
        source = try box.decodeIfPresent(String.self,forKey:.source) ?? ""
        thread = try box.decodeIfPresent(String.self,forKey:.thread) ?? ""
        title = try box.decodeIfPresent(String.self,forKey:.title) ?? ""
        ask = try box.decodeIfPresent(String.self,forKey:.ask)
        told = try box.decodeIfPresent(String.self,forKey:.told)
        date = try box.decodeIfPresent(Date.self,forKey:.date)
        // A newer build may add kinds. Reading an unknown one must not lock the library.
        evidence = Evidence(rawValue:try box.decodeIfPresent(String.self,forKey:.evidence) ?? "") ?? .mentioned
        checked = try box.decodeIfPresent(Date.self,forKey:.checked) ?? .distantPast
    }
    public var found: Bool { evidence != .none }
    /// A miss is worth another look after a week, or once the file has changed.
    public func isCurrent(for path: String, now: Date = Date()) -> Bool {
        if evidence == .linked { return true }
        let file = FileInfo(path)
        // Looked up while the assistant was still at work. Its explanation usually comes at the end.
        if told == nil, let born = file.created, checked.timeIntervalSince(born) < 1800, now.timeIntervalSince(checked) > 300 { return false }
        if evidence == .created { return true }
        if let changed = file.modified, changed > checked { return false }
        return found || now.timeIntervalSince(checked) < 7*86_400
    }
}
public extension Tool {
    /// The user's own link first, then what the records show.
    func conversation(_ path: String) -> Conversation? {
        if let link = origins?[path], !link.isEmpty { return link }
        guard let past = background?[path], past.found, let client = Conversation.Client(record:past.source) else { return nil }
        return Conversation(client:client,title:past.title,thread:past.thread)
    }
    mutating func learn(_ past: Background, about path: String) {
        guard files.contains(path) else { return }
        background = (background ?? [:]).merging([path:past]) { $1 }
    }
    /// One line for lists, when the user has not written a note.
    var story: String? {
        guard let past = background?[path], past.found else { return nil }
        return past.told ?? (past.title.isEmpty ? nil : past.title)
    }
}
extension Conversation.Client {
    init?(record: String) { if let match = Self.allCases.first(where:{ record.hasPrefix($0.rawValue) }) { self = match } else { return nil } }
}

/// Turns chat text into a short, readable excerpt.
public enum Excerpt {
    public static func clean(_ text: String, limit: Int = 140) -> String? {
        var s = String(text.prefix(20_000))
        for mark in ["## My request for Codex:","# My request for Codex:"] {
            if let range = s.range(of:mark) { s = String(s[range.upperBound...]) }
        }
        let opening = s.trimmingCharacters(in:.whitespacesAndNewlines)
        if automatic.contains(where:opening.hasPrefix) { return nil }
        for (pattern,with) in rules { s = s.replacingOccurrences(of:pattern,with:with,options:.regularExpression) }
        s = s.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).trimmingCharacters(in:.whitespaces)
        if let range = s.range(of:#"^My request:\s*"#,options:.regularExpression) { s.removeSubrange(range) }
        if automatic.contains(where:s.hasPrefix) { return nil }
        guard s.contains(where:{ $0.isLetter }) else { return nil }
        return s.count <= limit ? s : String(s.prefix(limit)).trimmingCharacters(in:.whitespaces) + "…"
    }
    /// Text an app wrote into the user's turn.
    private static let automatic = ["[Request interrupted","This session is being continued","Caveat:","Task (from the session"]
    /// Credentials never belong in the library, even when they were pasted into a chat.
    private static let secrets: [(String,String)] = [
        (#"(?i)(密码|口令|密钥|令牌|password|passwd|token|secret|api[_ -]?key)(["']?\s*(?:[:=：]|是|is)\s*["']?)[^\s"',，。；;}]+"#,"$1$2•••"),
        (#"(?i)\b(bearer|basic)\s+[-_A-Za-z0-9.=+/]{8,}"#,"$1 •••"),
        (#"(://[^/\s:@]+:)[^/\s@]+@"#,"$1•••@"),
        (#"\b(?:sk|pk|ghp|gho|xox[a-z]|AKIA|eyJ)[-_A-Za-z0-9.]{12,}"#,"•••"),
        (#"\b(?=[A-Za-z_-]*\d)[A-Za-z0-9_-]{32,}\b"#,"•••")
    ]
    private static let secretMatchers = secrets.map { Pattern($0.0) }
    /// The same patterns protect support handoffs and shareable toolkits.
    public static func containsSensitive(_ text:String) -> Bool {
        secretMatchers.contains { $0.found(in:text) }
    }
    private static let rules: [(String,String)] = [
        (#"&#x20;|&nbsp;"#," "),
        (#"(?m)^\s*\|.*$"#,""),
        (#"(?s)<([A-Za-z_][\w-]*)(?:\s[^>]*)?>.*?</\1>"#," "),
        (#"(?m)^#+ Files mentioned by the user:?.*$"#,""),
        (#"(?m)^#+ [^\n]*: /[^\n]*$"#,""),
        (#"!?\[([^\]\n]*)\]\((?:<[^>\n]*>|[^)\n]*)\)"#,"$1"),
        (#"(?m)^\s*(?:[-*>]|#+|\d+\.)\s+"#,""),
        (#"\*\*|`+"#,""),
    ] + secrets + [
        (#"(?<![\w:/])~?/(?:[^\s/，。；、）)"'“”]+/)+([^\s/，。；、）)"'“”]*)"#,"$1")
    ]
    /// Hides passwords and keys in text that is about to leave Tinymand. Everything else stays as it is.
    public static func redact(_ text: String) -> String {
        secrets.reduce(text) { $0.replacingOccurrences(of:$1.0,with:$1.1,options:.regularExpression) }
    }
    /// The nearest request that says something about this file. “继续” alone explains nothing.
    static func ask(_ recentFirst: [String], about name: String) -> String? {
        let stem = Array(URL(fileURLWithPath:name).deletingPathExtension().lastPathComponent.lowercased())
        let pairs = Set(stem.indices.dropLast().map { String(stem[$0...($0+1)]) }.filter { $0.allSatisfy(\.isLetter) })
        var best: (score:Double,text:String)?
        for (i,raw) in recentFirst.enumerated() {
            guard let text = clean(raw), text.count >= 6 else { continue }
            let low = text.lowercased()
            var score = Double(min(pairs.filter(low.contains).count,3)) * 1.5 - Double(i) * 0.6 - (text.count < 12 ? 1.5 : 0)
            if low.range(of:#"打不开|打开|启动|双击|一键|快捷|脚本|安装|自动|\.command|script|launch|shortcut|install"#,options:.regularExpression) != nil { score += 2 }
            if score > best?.score ?? -.infinity { best = (score,text) }
        }
        return best?.text
    }
    /// The assistant's own line about a file. Prefers one that says how to use it.
    static func told(_ messages: [String], about name: String) -> String? {
        var best: (score:Int,text:String)?
        for message in messages {
            for line in message.split(separator:"\n") where line.contains(name) {
                guard var text = clean(String(line),limit:170) else { continue }
                // Drops a trailing row of links.
                text = text.replacingOccurrences(of:#"(?<=[。.!！])[^。.!！]*·[^。!！]*$"#,with:"",options:.regularExpression)
                guard text.count >= 14, text.filter({ $0 == "·" }).count < 2 else { continue }
                let useful = text.range(of:#"(?i)双击|打开|运行|启动|用来|可以|会|double-click|\bruns?\b|\bopens?\b|\buse\b"#,options:.regularExpression) != nil
                let direct = text.range(of:#"(?i)双击|double-click"#,options:.regularExpression) != nil
                let score = (useful ? 100 : 0) + (direct ? 60 : 0) + min(text.count,60)
                if score > best?.score ?? 0 { best = (score,text) }
            }
        }
        return best?.text
    }
}
