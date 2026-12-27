import Foundation

public extension ToolKit {
    /// A preview contains local references only. It cannot be supplied in a kit.
    struct Reuse: Equatable, Sendable {
        public fileprivate(set) var ids: [String:UUID] = [:]
        public fileprivate(set) var files: [String:String] = [:]
        public fileprivate(set) var workspace: Workspace?
        public var count: Int { ids.count }
    }

    var requiredFileCount: Int {
        layout.keys.flatMap { [$0.target,$0.stop].compactMap { $0 } }.filter { scripts[$0] == nil }.count
    }

    /// Compare complete start/stop pairs. Never match a user's arbitrary script
    /// by display name. An existing on-disk file must be a managed, intact copy.
    func reuse(in base:Catalog,root:URL,bindings:[String:String],useScripts:Bool) -> Reuse {
        var result = Reuse()
        let fm = FileManager.default
        let top = root.standardizedFileURL
        func hasType(_ url:URL,_ type:FileAttributeType) -> Bool {
            (try? fm.attributesOfItem(atPath:url.path)[.type] as? FileAttributeType) == type
        }
        let readable = useScripts && !scripts.isEmpty && hasType(top,.typeDirectory)
        var checked = [String:String]()
        func identical(_ item:Tool,tokens:[String]) -> Bool {
            guard readable, item.files.count == tokens.count else { return false }
            let parent = URL(fileURLWithPath:item.path).deletingLastPathComponent().standardizedFileURL
            guard parent.deletingLastPathComponent().path == top.path, UUID(uuidString:parent.lastPathComponent) != nil,
                  hasType(parent,.typeDirectory) else { return false }
            let file = URL(fileURLWithPath:item.path).lastPathComponent
            guard file.range(of:#"^key-[1-9][0-9]{0,3}\.target\.command\z"#,options:.regularExpression) != nil else { return false }
            if let stop = item.stopPath {
                guard stop == parent.appendingPathComponent(file.replacingOccurrences(of:".target.",with:".stop.")).path else { return false }
            }
            for (path,token) in zip(item.files,tokens) {
                guard let attachment = scripts[token] else { return false }
                if checked[path] == nil {
                    guard let local = try? Script.read(path), local.executable else { return false }
                    checked[path] = local.digest
                }
                guard checked[path] == attachment.sha256 else { return false }
            }
            return true
        }

        var reserved = Set<UUID>()
        let steps = Set(layout.keys.flatMap(\.steps))
        let available = base.items.filter { !$0.isArchived }
        for key in layout.keys where key.kind != .workflow {
            guard let token = key.target else { continue }
            let included = useScripts && scripts[token] != nil
            let tokens = [token] + [key.stop].compactMap { $0 }
            let paths = tokens.compactMap { bindings[$0] }
            guard included || paths.count == tokens.count else { continue }
            let match = available.first { item in
                guard !reserved.contains(item.id),item.kind == key.kind,
                      !steps.contains(key.id) || item.canBeStep else { return false }
                if !included { return item.files == paths }
                guard item.isScript else { return false }
                // Retain a local rename, category or run mode. The original slot is
                // meaningful only inside a managed folder, with identical file bytes.
                let sameSlot = URL(fileURLWithPath:item.path).lastPathComponent == token + ".command"
                guard sameSlot || (item.title == key.title && item.category == key.category) else { return false }
                return identical(item,tokens:tokens)
            }
            guard let match else { continue }
            reserved.insert(match.id)
            result.ids[key.id] = match.id
            if included {
                for (token,path) in zip(tokens,match.files) { result.files[token] = path }
            }
        }
        for key in layout.keys where key.kind == .workflow {
            let ids = key.steps.compactMap { result.ids[$0] }
            guard ids.count == key.steps.count,
                  let flow = available.first(where:{ !reserved.contains($0.id) && $0.isWorkflow && $0.title == key.title &&
                      $0.category == key.category && $0.action?.steps == ids }) else { continue }
            result.ids[key.id] = flow.id
            reserved.insert(flow.id)
        }
        if result.ids.count == layout.keys.count {
            let members = layout.keys.filter(\.favorite).compactMap { result.ids[$0.id] }
            // A user may have deliberately rearranged or renamed the original space.
            let same = base.spaces.filter { $0.toolIDs.count == members.count && Set($0.toolIDs) == Set(members) }
            result.workspace = same.first { $0.name == name } ?? same.first
        }
        return result
    }
}
