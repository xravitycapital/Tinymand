import Foundation

public enum RunMode: String, Codable, CaseIterable, Sendable {
    case managed, terminal, form
    public var title: String { self == .form ? "弹窗输入" : self == .managed ? "后台运行" : "在终端运行" }
}
public enum Action: String, Codable, Sendable {
    case start, stop
}
public struct Tool: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var title: String
    public var path: String
    public var stopPath: String?
    public var category: String
    public var note: String
    public var mode: RunMode
    public var port: UInt16?
    public var action: ToolAction?
    public var monitorConfig: Monitor?
    public var pagePath: String?
    /// These preferences only make sense on the Mac where they were chosen.
    public var scriptOpensPage: Bool?
    public var resultLocation: ResultLocation?
    public var reportsResult: Bool?
    public var suggestedSpace: String?
    public var baseline: ReviewBaseline?
    public var hasRegistrationOptions:Bool { suggestedSpace != nil || resultLocation != nil || pagePath != nil || monitorConfig != nil }
    public var approvedSignals:[String]?
    public var stopIdentity: StopIdentity?
    public var archivedAt: Date?
    public var isArchived: Bool { archivedAt != nil }
    public var formerTitle: String?
    /// Local provenance only. Never put it in an exported layout or kit.
    public var importedKitName:String?
    public var favorite = false
    public var origins: [String:Conversation]?
    public var background: [String:Background]?
    public var position: Int?
    public var keyTitle: String?
    public var keySymbol: String?
    /// No longer shown. Kept so older libraries and shared layouts survive a round trip.
    public var keyColor: Int?
    public var allowPortCheck: Bool?
    public var displayKey: String { keyTitle.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    public var approved: [String: String] = [:]
    public var added = Date()
    public var isService: Bool { stopPath != nil || port != nil || monitorConfig != nil }
    public var files: [String] { [path, stopPath].compactMap { $0 } }
    public init(path: String, title: String? = nil, category: String? = nil, note: String = "",
                stopPath: String? = nil, port: UInt16? = nil, mode: RunMode = .managed) {
        self.path = path
        self.title = title ?? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        self.category = category ?? Suggestions.category(for: path)
        self.note = note
        self.stopPath = stopPath
        self.port = port
        self.mode = mode
    }
    public func matches(_ query:String,includingFolders:Bool=true) -> Bool {
        let targets=includingFolders ? files:files.map{($0 as NSString).lastPathComponent}
        let chats = files.compactMap { origins?[$0] }.map { $0.title + " " + $0.thread + " " + $0.client.rawValue }
        let past = files.compactMap { background?[$0] }.map { [$0.title,$0.ask ?? "",$0.told ?? "",$0.source].joined(separator:" ") }
        let text = ([title, formerTitle ?? "", category, note, keyTitle ?? "", importedKitName ?? "", port.map(String.init) ?? ""] + targets + chats + past).joined(separator: " ")
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy { text.localizedStandardContains($0) }
    }
    public func trusts(_ files: [Script]) -> Bool {
        !approved.isEmpty && self.files == files.map(\.path) &&
        approved.count == files.count && files.allSatisfy { approved[$0.path] == $0.digest }
    }
}

public struct Record: Identifiable, Codable, Sendable {
    public var id = UUID()
    public var tool: UUID
    public var title: String
    public var date = Date()
    public var startedAt: Date?
    public var testStamp: String?
    public var runFile: RunFile?
    public var action: Action
    public var result: String
    public var output: String
    public var failed: Bool
    public init(tool: Tool, action: Action, result: String, output: String = "", failed: Bool = false) {
        self.tool = tool.id
        self.title = tool.title
        self.action = action
        self.result = result
        self.output = output
        self.failed = failed
    }
}

public struct Catalog: Codable, Sendable {
    public var version = 1
    public var workspaces: [Workspace]?
    public var activeSpace: UUID?
    public var items: [Tool] = []
    public var roots: [String] = []
    public var ignored: [String] = []
    public var history: [Record] = []
    public var counts: [String:Usage]?
    public var monitor = true
    /// Nil preserves the established watch scope of pre-1.2 libraries.
    public var watchHomeFolder: Bool?
    public var needsWelcome: Bool?
    public var completionAlerts: Bool?
    public var keepLogs = true
    public var shortcut = false
    /// Whether local assistant records may be read. Nil until the user has been asked.
    public var readChats: Bool?
    public var expandedLookup: Bool?
    public var arrivalAlerts: Bool?
    public var shellRoots: [String]?
    public var pausedRoots: [String]?
    /// Tools that turned up by themselves, oldest first, until the user has looked at them.
    public var arrivals: [UUID]?
    public init() {}
    @discardableResult
    public mutating func insert(_ candidates: [Tool], manual: Bool = false) -> Int {
        var used = Set(items.flatMap(\.files))
        if !manual { used.formUnion(ignored) }
        let before = items.count
        for var item in candidates where used.isDisjoint(with: item.files) && item.path != item.stopPath {
            item.approved = [:]
            item.stopIdentity = nil
            item.approvedSignals = nil
            item.baseline = nil
            used.formUnion(item.files)
            if manual { ignored.removeAll { item.files.contains($0) } }
            items.append(item)
        }
        return items.count - before
    }
    public mutating func remove(_ item: Tool) {
        remove(ids:[item.id])
    }
    /// Only remove registrations. File operations are explicit and handled separately.
    public mutating func remove(ids:Set<UUID>) {
        guard !ids.isEmpty else {return}
        let paths=items.filter {ids.contains($0.id) && !$0.isWorkflow}.flatMap(\.files)
        for i in spaces.indices {workspaces?[i].toolIDs.removeAll{ids.contains($0)}}
        arrivals?.removeAll{ids.contains($0)}
        var known=Set(ignored)
        for path in paths where known.insert(path).inserted {ignored.append(path)}
        items.removeAll{ids.contains($0.id)}
        history.removeAll{ids.contains($0.tool)}
        for id in ids {counts?[id.uuidString]=nil}
    }
    public mutating func record(_ entry: Record) {
        var entry = entry
        if !keepLogs { entry.output = "" }
        history.insert(entry, at: 0)
        history = Array(history.prefix(150))
    }
}

public enum Suggestions {
    public static let groups = ["AI 服务", "科研工具", "教学工具", "内容生产", "系统维护", "开发工具", "其他"]
    public static func category(for path: String) -> String {
        let rules = [
            ["qwen", "ollama", "claude", "llama", "模型", "openai", "mlx"],
            ["中枢", "研究", "research", "投研", "论文", "预警", "zotero"],
            ["教学", "上课", "课程", "课堂", "实验室"],
            ["pipeline", "内容", "编辑", "周报", "排版"],
            ["维护", "安装", "清理", "网络", "掉线", "诊断", "备份", "磁盘"],
            ["项目", "build", "deploy", "dev", "启动", "server"]
        ]
        for (i, keys) in rules.enumerated() where keys.contains(where: { path.localizedCaseInsensitiveContains($0) }) {
            return groups[i]
        }
        return "其他"
    }
    // Pair only one unambiguous start and stop with a shared suffix in the same directory.
    public static func tools(_ paths: [String]) -> [Tool] {
        let paths = Array(Set(paths)).sorted()
        var starts: [String: [String]] = [:], stops: [String: [String]] = [:]
        for path in paths {
            let url = URL(fileURLWithPath: path)
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()
            for (start, words) in [(true, ["启动","开启","start","resume"]), (false, ["暂停","停止","关闭","stop","pause"])] {
                for word in words {
                    guard let range = stem.range(of: word),
                          range.lowerBound == stem.startIndex || ["启动","暂停","停止","开启","关闭"].contains(word) else { continue }
                    let tail = String(stem[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "-_ "))
                    guard !tail.isEmpty else { continue }
                    let key = url.deletingLastPathComponent().path + "/" + tail
                    if start { starts[key, default: []].append(path) } else { stops[key, default: []].append(path) }
                    break
                }
            }
        }
        var paired: [String: String] = [:]
        for (key, values) in starts where values.count == 1 && stops[key]?.count == 1 {
            if let end = stops[key]?.first, end != values[0], !starts.values.joined().contains(end),
               !stops.values.joined().contains(values[0]) { paired[values[0]] = end }
        }
        let ends = Set(paired.values)
        return paths.filter { !ends.contains($0) }.map { path in
            var item = Tool(path: path, stopPath: paired[path], mode: URL(fileURLWithPath:path).pathExtension.lowercased() == "command" ? .terminal : .managed)
            item.title = DisplayNames.cleaned(item.title)
            if let script = try? Script.read(path) {
                if script.interactive { item.mode = .terminal }
                let beginning = String(decoding:script.source.utf8.prefix(65536),as:UTF8.self)
                if let title = Script.declaredTitle(beginning) { item.title = title }
                if item.category == "其他", let action = Clue.read(beginning).first {
                    switch action.kind {
                    case .assistant, .model: item.category = "AI 服务"
                    case .node, .python, .update, .container: item.category = "开发工具"
                    case .network, .copy, .install, .start, .stop: item.category = "系统维护"
                    default: break
                    }
                }
                item.note = script.summary
            }
            return item
        }
    }
}
