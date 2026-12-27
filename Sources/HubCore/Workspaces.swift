import Foundation

/// A workspace is an ordered selection of references, never a copy of a tool or its trust.
/// The built-in pad keeps the pre-1.0 favorite and position fields unchanged.
public struct Workspace: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var toolIDs: [UUID]
    public init(name: String, toolIDs:[UUID] = []) {
        self.id = UUID(); self.name = name; self.toolIDs = toolIDs
    }
}
public extension Catalog {
    var spaces:[Workspace] { workspaces ?? [] }
    var currentSpace:Workspace? { spaces.first { $0.id == activeSpace } }
    func isPinned(_ tool:Tool) -> Bool { currentSpace?.toolIDs.contains(tool.id) ?? tool.favorite }
    func pinnedAnywhere(_ tool:Tool) -> Bool { tool.favorite || spaces.contains { $0.toolIDs.contains(tool.id) } }
    var workspaceKeys:[Tool] {
        guard let space = currentSpace else { return defaultKeys }
        let map = Dictionary(items.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
        return space.toolIDs.compactMap { map[$0] }.filter { !$0.isArchived }
    }
    mutating func validateSpaces() throws {
        let ids = Set(items.map(\.id))
        guard Set(spaces.map(\.id)).count == spaces.count else { throw Issue("工作空间编号重复") }
        workspaces = try workspaces?.map { item in
            var next = item
            guard !next.name.isEmpty,Set(item.toolIDs).count == item.toolIDs.count else { throw Issue("工作空间数据不完整") }
            next.toolIDs.removeAll { !ids.contains($0) }
            return next
        }
        if currentSpace == nil { activeSpace = nil }
    }
    mutating func selectSpace(_ id: UUID?) {
        activeSpace = spaces.contains(where:{ $0.id == id }) ? id : nil
    }
    func workspaceNameError(_ name:String,except id:UUID? = nil) -> String? {
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if clean.isEmpty { return "请填写工作空间名称。" }
        if clean.count > 30 || clean.contains(where:{ $0.isNewline || $0.isASCII && $0.asciiValue! < 32 }) {
            return "名称最多 30 个字，请勿换行。"
        }
        if ["默认","默认空间","default"].contains(clean.lowercased()) ||
            spaces.contains(where:{ $0.id != id && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }) {
            return "这个工作空间名称已在使用，换一个试试。"
        }
        return nil
    }
    mutating func updateSpace(id:UUID?,name:String,members:[UUID]) throws {
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if let issue = workspaceNameError(clean,except:id) { throw Issue(issue) }
        let present = Set(items.map(\.id))
        guard Set(members).count == members.count, members.allSatisfy(present.contains) else { throw Issue("工具已变更，请重新选择。") }
        var updated = spaces
        if let id {
            guard let index = updated.firstIndex(where:{ $0.id == id }) else { throw Issue("工作空间不存在") }
            updated[index].toolIDs = members; updated[index].name = clean
            activeSpace = id
        } else {
            let entry = Workspace(name:clean,toolIDs:members)
            updated.append(entry)
            activeSpace = entry.id
        }
        workspaces = updated
    }
    mutating func deleteSpace(_ id: UUID) {
        workspaces?.removeAll { $0.id == id }
        if activeSpace == id { activeSpace = nil }
    }
    mutating func replaceReference(_ id:UUID,with replacement:UUID? = nil) {
        guard var list = workspaces else { return }
        for i in list.indices {
            var seen = Set<UUID>()
            list[i].toolIDs = list[i].toolIDs.compactMap { old in
                guard let n = old == id ? replacement : old, seen.insert(n).inserted else { return nil }
                return n
            }
        }
        workspaces = list
    }
    mutating func togglePinned(_ id:UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), !items[index].isArchived else { return }
        if let i = spaces.firstIndex(where:{ $0.id == activeSpace }) {
            if spaces[i].toolIDs.contains(id) { workspaces?[i].toolIDs.removeAll { $0 == id } }
            else { workspaces?[i].toolIDs.append(id) }
        } else {
            let next = (defaultKeys.compactMap(\.position).max() ?? -1) + 1
            items[index].favorite.toggle()
            items[index].position = items[index].favorite ? next : nil
        }
        settle(id)
    }
}
