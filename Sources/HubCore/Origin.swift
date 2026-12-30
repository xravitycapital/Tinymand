import Foundation

public struct Conversation: Codable, Equatable, Sendable {
    public enum Client: String, Codable, CaseIterable, Sendable { case codex = "Codex", claude = "Claude", cursor = "Cursor", deepSeek = "DeepSeek Harness", openCode = "OpenCode" }
    public var client: Client
    public var title: String
    public var thread: String
    public var hint: String?
    public init(client: Client = .codex, title: String = "", thread: String = "", hint: String? = nil) {
        self.client = client
        self.title = title
        self.thread = thread
        self.hint = hint
    }
    public var isEmpty: Bool { title.isEmpty && thread.isEmpty }
    public var displayName: String { title.isEmpty ? client.rawValue + " · " + String(thread.prefix(8)) : title }
    public var url: URL? {
        guard client == .codex, let id = UUID(uuidString:thread) else { return nil }
        return URL(string:"codex://threads/" + id.uuidString.lowercased())
    }
}
public struct FileInfo {
    public let created: Date?
    public let modified: Date?
    public let bytes: Int?
    public let executable: Bool
    public init(_ path: String) {
        let attrs = try? FileManager.default.attributesOfItem(atPath:path)
        created = attrs?[.creationDate] as? Date
        modified = attrs?[.modificationDate] as? Date
        bytes = (attrs?[.size] as? NSNumber)?.intValue
        executable = FileManager.default.isExecutableFile(atPath:path)
    }
}
public extension Tool {
    mutating func link(_ chat: Conversation, to file: String) {
        guard files.contains(file) else { return }
        var links = origins ?? [:]
        links[file] = chat
        origins = links
    }
    var stopName: String { stopPath?.contains("暂停") == true ? "暂停" : "停止" }
}
