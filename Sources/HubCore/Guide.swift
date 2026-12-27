import Foundation

/// Picks a first set of keys so a new user does not start with an empty pad.
/// Only suggests what to show. Never approves, runs, renames or switches a tool.
public enum Starter {
    public static let size = 6
    private static let unsuitable = ["安装","卸载","清理","删除","重置","验收","测试","停止","关闭","暂停",
                                     "install","uninstall","clean","delete","remove","reset","test","stop"]
    /// One-off and destructive tools stay out of the automatic pick. They can still be added by hand.
    public static func suits(_ tool:Tool,_ facts:ToolFacts?) -> Bool {
        guard !tool.isArchived, !tool.favorite else { return false }
        let name = tool.title + " " + URL(fileURLWithPath:tool.path).deletingPathExtension().lastPathComponent
        let words = Set(name.lowercased().split { !$0.isLetter }.map(String.init))
        for word in unsuitable {
            let ascii = word.allSatisfy(\.isASCII)
            if ascii ? words.contains(word) : name.contains(word) { return false }
        }
        guard let facts else { return true }
        if facts.missing || facts.installer || facts.sameFolder != nil || facts.redirects != nil { return false }
        return !(tool.isScript && [.permission,.missing].contains(facts.assessment.reason))
    }
    /// Most used first, then most recent. At most two per folder until every folder had a turn.
    public static func pick(_ catalog:Catalog,facts:[UUID:ToolFacts],limit:Int = size) -> [UUID] {
        guard limit > 0 else { return [] }
        let ranked = catalog.items.filter { suits($0,facts[$0.id]) }.sorted { a,b in
            let ua = catalog.usage(a), ub = catalog.usage(b)
            let na = ua.total + (facts[a.id]?.systemCount ?? 0), nb = ub.total + (facts[b.id]?.systemCount ?? 0)
            if na != nb { return na > nb }
            let da = facts[a.id]?.last(ua) ?? ua.last ?? .distantPast, db = facts[b.id]?.last(ub) ?? ub.last ?? .distantPast
            if da != db { return da > db }
            if a.isService != b.isService { return a.isService }
            let order = a.title.localizedStandardCompare(b.title)
            return order == .orderedSame ? a.path < b.path : order == .orderedAscending
        }
        var perFolder = [String:Int](), first = [UUID](), rest = [UUID]()
        for tool in ranked {
            let folder = tool.isWorkflow ? tool.id.uuidString : URL(fileURLWithPath:tool.path).deletingLastPathComponent().path
            perFolder[folder,default:0] += 1
            if perFolder[folder]! <= 2 { first.append(tool.id) } else { rest.append(tool.id) }
        }
        return Array((first + rest).prefix(limit))
    }
}
public extension Catalog {
    /// Appends keys after the existing ones. Unknown, archived and already pinned items are ignored.
    @discardableResult mutating func pin(_ ids:[UUID]) -> Int {
        if let index = spaces.firstIndex(where: { $0.id == activeSpace }) {
            var known = Set(spaces[index].toolIDs)
            let available = Set(items.filter { !$0.isArchived }.map(\.id))
            let additions = ids.filter { available.contains($0) && known.insert($0).inserted }
            workspaces?[index].toolIDs.append(contentsOf:additions)
            for id in additions { settle(id) }
            return additions.count
        }
        var next = (pinned.compactMap(\.position).max() ?? -1) + 1
        var added = 0
        for id in ids {
            guard let i = items.firstIndex(where:{ $0.id == id }), !items[i].favorite, !items[i].isArchived else { continue }
            items[i].favorite = true; items[i].position = next
            next += 1; added += 1
        }
        return added
    }
}

/// One suggestion at a time. To teach Tinymand a new hint, add a case and its rule in `next`.
public enum Tip: Equatable, Sendable {
    case fillPad(Int), trace(Int), skipTerminal(Int), tidy(Int)
    public var id: String {
        switch self {
        case .fillPad: "fillPad"
        case .trace: "trace"
        case .skipTerminal: "skipTerminal"
        case .tidy: "tidy"
        }
    }
    public static func next(_ catalog:Catalog,facts:[UUID:ToolFacts],quiet:Int,untidy:Int,untraced:Int = 0,dismissed:Set<String> = []) -> Tip? {
        let candidates = catalog.pinned.isEmpty ? Starter.pick(catalog,facts:facts).count : 0
        let all:[(Tip,Bool)] = [(.fillPad(candidates),candidates > 0),(.trace(untraced),untraced > 0),(.skipTerminal(quiet),quiet > 0),(.tidy(untidy),untidy > 0)]
        return all.first { $0.1 && !dismissed.contains($0.0.id) }?.0
    }
}
