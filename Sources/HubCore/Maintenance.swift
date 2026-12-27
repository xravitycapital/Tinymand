import Foundation
import CryptoKit

/// A configuration backup is not an executable toolkit. Never restore consent, logs or scan scope.
public struct ManualBackup:Sendable {
    private struct Envelope:Codable {
        var format = "tinymand.backup"
        var version = 1
        let payload:Data
        let digest:Data
    }
    public let catalog:Catalog
    public init(_ input:Catalog) throws {
        func valid(_ s:String) -> Bool {
            !s.isEmpty && s.count <= 4096 && s.rangeOfCharacter(from:.controlCharacters) == nil
        }
        func path(_ s:String) -> Bool {
            valid(s) && s.hasPrefix("/") && s != "/" && !s.contains("//") &&
            (s as NSString).standardizingPath == s
        }
        guard (1...4).contains(input.version),input.items.count <= 10000,input.spaces.count <= 1000 else { throw Issue("备份格式或版本不受支持。") }
        var clean = Catalog(), ids = Set<UUID>(), paths = Set<String>()
        clean.version = 4
        clean.readChats = false
        clean.monitor = false
        clean.watchHomeFolder = false
        clean.keepLogs = false
        for var t in input.items {
            guard ids.insert(t.id).inserted,valid(t.title),valid(t.category),
                  t.port != 0,(t.action?.version ?? 1) == 1,
                  t.position.map({ (0...1000000).contains($0) }) ?? true else { throw Issue("备份中的工具信息无效。") }
            if t.isWorkflow {
                guard t.path == "workflow:" + t.id.uuidString else { throw Issue("工作流数据不完整。") }
            } else {
                guard t.action?.steps.isEmpty != false,t.files.allSatisfy({ path($0) && paths.insert($0).inserted }) else { throw Issue("备份中有重复或无效路径。") }
            }
            guard t.isScript || (!t.isService && t.pagePath == nil && t.resultLocation == nil) else { throw Issue("备份中的工具信息无效。") }
            try t.validateSuggestions()
            t.approved = [:]; t.approvedSignals = nil; t.baseline = nil; t.stopIdentity = nil
            t.background = nil; t.origins = nil; t.allowPortCheck = nil; t.suggestedSpace = nil
            t.note = ""; t.importedKitName = nil; t.formerTitle = nil
            clean.items.append(t)
        }
        for t in clean.items where t.isWorkflow { _ = try clean.plan(for:t) }
        guard Set(input.spaces.map(\.id)).count == input.spaces.count,
              input.activeSpace.map({ id in input.spaces.contains { $0.id == id } }) ?? true else { throw Issue("工作空间数据不完整") }
        for w in input.spaces {
            guard clean.workspaceNameError(w.name) == nil, Set(w.toolIDs).count == w.toolIDs.count,
                  Set(w.toolIDs).isSubset(of:ids) else { throw Issue("工作空间数据不完整") }
            if clean.workspaces == nil { clean.workspaces = [] }
            clean.workspaces?.append(w)
        }
        clean.activeSpace = input.activeSpace
        clean.counts = [:]
        for t in clean.items {
            let usage = input.usage(t)
            guard (0...1_000_000_000).contains(usage.starts),(0...1_000_000_000).contains(usage.stops) else { throw Issue("备份中的工具信息无效。") }
            clean.counts?[t.id.uuidString] = usage
        }
        catalog = clean
    }
    public func write(to url:URL) throws {
        let payload = try JSONEncoder().encode(catalog)
        let data = try JSONEncoder().encode(Envelope(payload:payload,digest:Data(SHA256.hash(data:payload))))
        guard data.count <= 16*1024*1024 else { throw Issue("备份超过 16 MB。") }
        guard url.isFileURL, !FileManager.default.fileExists(atPath:url.path) else { throw Issue("文件已存在，请另选名称。") }
        try data.write(to:url,options:.withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    public static func read(_ url:URL) throws -> Self {
        let attr = try FileManager.default.attributesOfItem(atPath:url.path)
        guard url.isFileURL, attr[.type] as? FileAttributeType == .typeRegular,
              (attr[.size] as? NSNumber)?.intValue ?? .max <= 16*1024*1024 else { throw Issue("备份格式或版本不受支持。") }
        let data = try Data(contentsOf:url)
        guard let file = try? JSONDecoder().decode(Envelope.self,from:data), file.format == "tinymand.backup",
              file.version == 1, file.digest == Data(SHA256.hash(data:file.payload)),
              let decoded = try? JSONDecoder().decode(Catalog.self,from:file.payload) else { throw Issue("备份不完整或校验失败。") }
        return try Self(decoded)
    }
}

public extension Library {
    /// Protect the exact pre-operation bytes. Write once, read back, and undo a failed replacement.
    @discardableResult func replaceSafely(_ next:Catalog) throws -> URL? {
        let fm = FileManager.default
        let existing = fm.fileExists(atPath:catalog.path)
        let original = existing ? try Data(contentsOf:catalog) : nil
        var safety:URL?
        if let original {
            let folder = folder.appendingPathComponent("Backups",isDirectory:true)
            try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let copy = folder.appendingPathComponent("before-change-"+UUID().uuidString+".json")
            try original.write(to:copy,options:.withoutOverwriting)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:copy.path)
            guard fm.contentsEqual(atPath:catalog.path,andPath:copy.path) else { throw Issue("资料库已变化，请重新预览。") }
            safety = copy
        }
        do {
            try save(next)
            let persisted = try load()
            guard persisted.items == next.items,persisted.spaces == next.spaces,persisted.activeSpace == next.activeSpace else { throw Issue("保存失败") }
        } catch {
            if let original {
                try original.write(to:catalog,options:.atomic)
                try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:catalog.path)
            } else if fm.fileExists(atPath:catalog.path) { try fm.removeItem(at:catalog) }
            throw error
        }
        return safety
    }
}

public struct ProjectRepair:Sendable {
    public struct Row:Identifiable,Sendable {
        public var id:UUID { original.id }
        public let original:Tool
        public let paths:[String]
        public let digests:[String]
        public var state:State
        public enum State:String,Sendable {
            case matched = "内容一致", review = "内容待核对", missing = "未找到", ambiguous = "多个同名文件", conflict = "路径冲突", invalid = "文件不可用"
        }
        public var selectable:Bool { state == .matched || state == .review }
    }
    public let root:URL
    public let rows:[Row]
    public let limited:Bool
    public init(catalog:Catalog,root:URL) throws {
        let fm = FileManager.default
        guard root.isFileURL, root.path != "/", (try fm.attributesOfItem(atPath:root.path))[.type] as? FileAttributeType == .typeDirectory else { throw Issue("请选择新项目文件夹。") }
        self.root = root
        let moved = catalog.items.filter { $0.isScript && !$0.isArchived && $0.files.contains { !fm.fileExists(atPath:$0) } }
        let wanted = Set(moved.flatMap(\.files).map { ($0 as NSString).lastPathComponent })
        var byName = [String:[String]](), incomplete = false, count = 0
        guard let walk = fm.enumerator(at:root,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],
            options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in incomplete = true; return true}) else { throw Issue("无法读取项目文件夹。") }
        for case let file as URL in walk {
            if Task.isCancelled { throw CancellationError() }
            count += 1
            if count > 20000 { incomplete = true; break }
            guard let attr = try? file.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]), attr.isSymbolicLink != true else { walk.skipDescendants();continue }
            if attr.isDirectory == true {
                if !DiskSweep.passes(file.lastPathComponent) || walk.level > 14 { walk.skipDescendants() }
                continue
            }
            if wanted.contains(file.lastPathComponent), DiskSweep.ordinary(file.path) {
                byName[file.lastPathComponent,default:[]].append(file.standardizedFileURL.path)
            }
        }
        limited = incomplete
        var proposed = [Row]()
        let registered = Set(catalog.items.flatMap(\.files))
        for tool in moved {
            var state = Row.State.matched, paths = [String](), digests = [String]()
            for prior in tool.files {
                var path = prior
                if !fm.fileExists(atPath:prior) {
                    let candidates = byName[(prior as NSString).lastPathComponent] ?? []
                    guard candidates.count == 1 else { state = candidates.isEmpty ? .missing : .ambiguous; break }
                    path = candidates[0]
                    if registered.contains(path) { paths.append(path); state = .conflict; break }
                }
                paths.append(path)
                guard let script = try? Script.read(path),script.executable || tool.mode == .form else { state = .invalid; break }
                if tool.approved[prior] != script.digest || incomplete { state = .review }
                digests.append(script.digest)
            }
            proposed.append(Row(original:tool,paths:paths,digests:digests,state:state))
        }
        let counts = Dictionary(grouping:proposed.filter(\.selectable).flatMap(\.paths),by:{ $0 })
        rows = proposed.map { row in
            var row = row
            if row.selectable && row.paths.contains(where:{ (counts[$0]?.count ?? 0) > 1 }) { row.state = .conflict }
            return row
        }
    }

    public func applying(_ ids:Set<UUID>,to catalog:Catalog) throws -> Catalog {
        guard !ids.isEmpty,ids.isSubset(of:Set(rows.filter(\.selectable).map(\.id))) else { throw Issue("请检查选中的工具。") }
        var next = catalog
        for row in rows where ids.contains(row.id) {
            guard let idx = next.items.firstIndex(of:row.original), row.paths.count == row.original.files.count else { throw Issue("工具已变更，请重新选择。") }
            for (prior,path) in zip(row.original.files,row.paths) where prior != path {
                guard !FileManager.default.fileExists(atPath:prior), DiskSweep.ordinary(path),
                      URL(fileURLWithPath:path).resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path+"/") else { throw Issue("文件已变更") }
            }
            let proposal = try ScriptRepair(row.original,start:row.paths[0],stop:row.paths.count == 2 ? row.paths[1] : nil,in:next)
            guard proposal.scripts.map(\.digest) == row.digests else { throw Issue("文件已变更") }
            var item = proposal.candidate
            item.allowPortCheck = nil
            next.items[idx] = item
        }
        for i in next.items.indices where !ids.isDisjoint(with:next.items[i].action?.steps ?? []) { next.items[i].approved = [:] }
        return next
    }
}
