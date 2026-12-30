import Foundation

/// The only format that can enter from an external producer. No trust or run flag.
public struct Registration: Codable, Sendable {
    public var version = 1
    public let path: String
    public var title: String?
    public var category: String?
    public var note: String?
    public var stop: String?
    public var port: UInt16?
    public var mode: RunMode?
    public var origin: Conversation?
    public var kind: ActionKind?
    public var monitor: Monitor?
    public var pagePath: String?
    public var scriptOpensPage: Bool?
    public var resultLocation: ResultLocation?
    public var reportsResult: Bool?
    public var workspace: String?
    public init(path: String) { self.path = path }
    public func tool() throws -> Tool {
        guard version == 1, port != 0, path != stop, (title?.count ?? 0) <= 120,
              (category?.count ?? 0) <= 40, (note?.count ?? 0) <= 2000,
              [title,category].compactMap({$0}).allSatisfy({ !$0.isEmpty && !$0.contains("\n") }) else {
            throw Issue("登记参数无效或版本过新。")
        }
        if let workspace {
            guard Catalog().workspaceNameError(workspace) == nil else { throw Issue("请检查建议的工作空间名称。") }
        }
        if let kind,kind != .script {
            guard pagePath == nil, scriptOpensPage == nil, resultLocation == nil, reportsResult == nil else { throw Issue("Not a script") }
            guard kind != .workflow, stop == nil, port == nil, mode == nil, monitor == nil else { throw Issue("Not a script") }
            var target = try Tool.openTarget(path,kind:kind)
            target.title = title ?? target.title
            target.category = category ?? target.category
            target.note = note ?? ""
            target.suggestedSpace = workspace
            if let origin { target.link(origin,to:path) }
            return target
        }
        try monitor?.validate(port:port)
        let files = try [path,stop].compactMap { $0 }.map { path -> Script in
            guard path == URL(fileURLWithPath: path).standardizedFileURL.path else { throw Issue("需要规范的绝对路径。") }
            return try Script.read(path)
        }
        let suggested: RunMode = files.contains { $0.interactive || URL(fileURLWithPath:$0.path).pathExtension.lowercased() == "command" } ? .terminal : .managed
        var result = Tool(path: path, title: title, category: category, note: note ?? files[0].summary,
                    stopPath: stop, port: port, mode: mode ?? suggested)
        if mode == .form && result.inputPrompt(files) == nil { throw Issue("无法确认弹窗输入格式，请保留原方式。") }
        if title == nil { result.title = DisplayNames.cleaned(result.title) }
        result.monitorConfig = monitor
        result.pagePath = pagePath
        result.scriptOpensPage = scriptOpensPage
        result.suggestedSpace = workspace
        result.resultLocation = resultLocation
        result.reportsResult = reportsResult
        try result.validateSuggestions()
        if let origin {
            guard origin.title.count <= 200, origin.thread.isEmpty || UUID(uuidString:origin.thread) != nil else { throw Issue("对话标识无效") }
            for file in result.files { result.link(origin,to:file) }
        }
        return result
    }
}

public struct Library: Sendable {
    public let folder: URL
    public var catalog: URL { folder.appendingPathComponent("catalog.json") }
    public var needsInitialDiscovery: Bool { !FileManager.default.fileExists(atPath:catalog.path) }
    public var inbox: URL { folder.appendingPathComponent("Inbox", isDirectory: true) }
    public init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TapRow", isDirectory: true)
    }
    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(value)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    public func load() throws -> Catalog {
        guard FileManager.default.fileExists(atPath: catalog.path) else { return Catalog() }
        var result = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: catalog))
        guard (1...4).contains(result.version),Set(result.items.map(\.id)).count == result.items.count,
              result.items.allSatisfy({ ($0.action?.version ?? 1) == 1 }) else { throw Issue("资料库版本过新，请升级应用。") }
        try result.validateSpaces()
        return result
    }
    public func save(_ value: Catalog) throws {
        var updated = value
        // Automatically matched history belongs to the running app only.
        for i in updated.items.indices { updated.items[i].background = nil }
        if value.version == 1 && FileManager.default.fileExists(atPath:catalog.path) {
            let backup = folder.appendingPathComponent("catalog.before-v2.json")
            if !FileManager.default.fileExists(atPath:backup.path) { try FileManager.default.copyItem(at:catalog,to:backup) }
        }
        try updated.validateSpaces()
        let v3 = value.version >= 3 || value.workspaces != nil || value.items.contains { $0.pagePath != nil || $0.resultLocation != nil }
        if v3 && value.version < 3 && FileManager.default.fileExists(atPath:catalog.path) {
            let backup = folder.appendingPathComponent("catalog.before-v3.json")
            if !FileManager.default.fileExists(atPath:backup.path) { try FileManager.default.copyItem(at:catalog,to:backup) }
        }
        let v4 = value.version >= 4 || value.watchHomeFolder != nil || value.completionAlerts != nil ||
            value.items.contains { $0.baseline != nil || $0.suggestedSpace != nil || $0.reportsResult == true }
        if v4 && value.version < 4 && FileManager.default.fileExists(atPath:catalog.path) {
            let backup = folder.appendingPathComponent("catalog.before-v4.json")
            if !FileManager.default.fileExists(atPath:backup.path) { try FileManager.default.copyItem(at:catalog,to:backup) }
        }
        updated.version = v4 ? 4 : (v3 ? 3 : 2)
        try write(updated,to:catalog)
    }
    public func enqueue(_ manifest: Manifest) throws {
        _ = try manifest.validate()
        guard try JSONEncoder().encode(manifest).count <= 1_048_576 else { throw Issue("Manifest too large") }
        try write(manifest,to:inbox.appendingPathComponent(UUID().uuidString+".manifest.json"))
    }
    public func enqueue(_ request: Registration) throws {
        _ = try request.tool()
        guard try JSONEncoder().encode(request).count < 65536 else { throw Issue("Registration too large") }
        try write(request, to: inbox.appendingPathComponent(UUID().uuidString + ".json"))
    }
    public func pending() throws -> [(URL,Tool)] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: inbox.path) else { return [] }
        let incoming = try fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var result: [(URL,Tool)] = []
        for url in incoming.filter({ $0.pathExtension == "json" }).prefix(200) {
            do {
                if url.lastPathComponent.hasSuffix(".manifest.json") {
                    let items = try Manifest.read(url).validate()
                    result += items.map { (url,$0) }
                    continue
                }
                let values = try url.resourceValues(forKeys: [.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink == false, (values.fileSize ?? 0) < 65536 else {
                    throw Issue("登记文件无效")
                }
                let bytes = try Data(contentsOf:url)
                let request = try JSONDecoder().decode(Registration.self,from:bytes)
                // Legacy single registrations ignore extra fields. The typed decoder cannot grant trust.
                // New suggestions use the strict manifest allowlist, including nested fields.
                if request.pagePath != nil || request.scriptOpensPage != nil || request.resultLocation != nil ||
                    request.reportsResult != nil || request.workspace != nil {
                    guard let entry = try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                          Manifest.validFields(entry) else { throw Issue("登记文件无效") }
                }
                result.append((url,try request.tool()))
            } catch {
                try fm.moveItem(at: url, to: url.appendingPathExtension("rejected-" + UUID().uuidString))
            }
        }
        return result
    }
}

public protocol DiscoveryProvider {
    func scan(roots: [String], excluding: Set<String>) -> Scan
}
public struct Scan: Sendable {
    public var tools: [Tool] = []
    public var skipped = 0
    public var limited = false
    public init() {}
}
public struct CommandFolders: DiscoveryProvider {
    public init() {}
    public func scan(roots: [String], excluding: Set<String>) -> Scan {
        let ignore: Set = ["node_modules","Library","venv","__pycache__","DerivedData","Pods","vendor","target","dist","build","vendor.bundle"]
        var scan = Scan()
        var found = Set<String>()
        let keys: [URLResourceKey] = [.isRegularFileKey,.isSymbolicLinkKey,.isDirectoryKey]
        rootLoop: for path in roots {
            let root = URL(fileURLWithPath: path, isDirectory: true)
            var seen = 0
            guard let iter = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles,.skipsPackageDescendants], errorHandler: { _,_ in scan.skipped += 1; return true }) else {
                scan.skipped += 1
                continue
            }
            for case let file as URL in iter {
                seen += 1
                if seen > 100000 { scan.limited = true; continue rootLoop }
                guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    if ignore.contains(file.lastPathComponent) || iter.level >= 10 { iter.skipDescendants() }
                } else if values.isRegularFile == true, file.pathExtension.lowercased() == "command", !excluding.contains(file.standardizedFileURL.path) {
                    found.insert(file.standardizedFileURL.path)
                    if found.count >= 500 { scan.limited = true; break rootLoop }
                }
            }
        }
        scan.tools = Suggestions.tools(Array(found))
        return scan
    }
}
