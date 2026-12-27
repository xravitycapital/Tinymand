import Foundation

public struct Manifest: Codable, Sendable, Identifiable {
    public var id: String { format }
    public var format = "taprow.manifest"
    public var version = 1
    public let entries: [Registration]
    public init(entries:[Registration]) { self.entries = entries }
    public static func read(_ url: URL) throws -> Manifest {
        let raw = try boundedJSON(url)
        let object = try JSONSerialization.jsonObject(with:raw)
        let allowed = Set(["version","path","title","category","note","kind","stop","mode","port","origin","monitor"])
        guard let root = object as? [String:Any], Set(root.keys) == ["format","version","entries"],
              let entries = root["entries"] as? [[String:Any]], entries.allSatisfy({ Set($0.keys).isSubset(of:allowed) }) else {
            throw Issue("Unknown manifest field. Commands and trust flags are not allowed.")
        }
        let m = try JSONDecoder().decode(Manifest.self,from:raw)
        _ = try m.validate()
        return m
    }
    public func validate() throws -> [Tool] {
        guard format == "taprow.manifest",version == 1,(1...100).contains(entries.count) else { throw Issue("Expected manifest v1, 1–100 entries") }
        var used = Set<String>()
        return try entries.map {
            let item = try $0.tool()
            guard used.isDisjoint(with:item.files) else { throw Issue("Duplicate target in manifest") }
            used.formUnion(item.files)
            return item
        }
    }
}
