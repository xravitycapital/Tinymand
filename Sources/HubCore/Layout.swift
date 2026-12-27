import Foundation

/// A positive list of portable fields. Never encode a Tool or Catalog into a share file.
public struct Layout: Codable, Sendable, Identifiable {
    public var id: String { format }
    public var format = "taprow.layout"
    public var version = 1
    public struct Key: Codable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var category: String
        public var kind: ActionKind
        public var mode: RunMode
        public var favorite: Bool
        public var caption: String?
        public var symbol: String?
        public var color: Int?
        public var target: String?
        public var stop: String?
        public var steps: [String]
    }
    public var keys: [Key]
    public init(_ catalog: Catalog, onlyFavorites: Bool = false) throws {
        let pinned = onlyFavorites ? catalog.pinned : catalog.defaultKeys
        let chosen = Set(pinned.map(\.id))
        let deps = Set(pinned.flatMap { $0.action?.steps ?? [] })
        let selected = pinned + catalog.items.filter { !$0.isArchived && !chosen.contains($0.id) && (!onlyFavorites || deps.contains($0.id)) }
        guard Set(selected.map(\.id)).count == selected.count else { throw Issue("Duplicate ID") }
        let ids = Dictionary(uniqueKeysWithValues:selected.enumerated().map { ($0.element.id,"key-\($0.offset+1)") })
        let serviceIDs = Set(selected.filter(\.isService).map(\.id))
        guard !selected.contains(where:{ $0.isWorkflow && !serviceIDs.isDisjoint(with:$0.action?.steps ?? []) }) else {
            throw Issue("含服务的工作流需在本机设置，请单独分享各步骤。")
        }
        self.keys = try selected.map { t in
            let id = ids[t.id]!
            let steps = try (t.action?.steps ?? []).map { step -> String in
                guard let ref = ids[step] else { throw Issue("Missing workflow step") }
                return ref
            }
            return Key(id:id,title:t.title,category:t.category,kind:t.kind,mode:t.mode,
                       favorite:chosen.contains(t.id),caption:t.keyTitle,symbol:t.keySymbol,color:t.keyColor,
                       target:t.isWorkflow ? nil : id+".target",stop:t.stopPath == nil ? nil : id+".stop",steps:steps)
        }
        try validate()
    }
    public func validate() throws {
        guard format == "taprow.layout", version == 1, (1...500).contains(keys.count),
              Set(keys.map(\.id)).count == keys.count else { throw Issue("Invalid layout or no keys selected") }
        for k in keys {
            let labels = [k.title,k.category,k.caption ?? "",k.symbol ?? ""]
            guard k.id.range(of:#"^key-[1-9][0-9]{0,3}\z"#,options:.regularExpression) != nil,
                  labels.allSatisfy({ $0.count <= 160 && !$0.contains("/") && !$0.contains("\\") && !$0.contains("\n") }),
                  !k.title.isEmpty,!k.category.isEmpty,(0..<6).contains(k.color ?? 0),
                  k.target == (k.kind == .workflow ? nil : k.id+".target"),
                  k.stop == nil || (k.stop == k.id+".stop" && k.kind == .script) else {
                throw Issue("Invalid key, or a label contains a path separator")
            }
            if k.kind == .workflow {
                guard (1...20).contains(k.steps.count),Set(k.steps).count == k.steps.count,
                      k.steps.allSatisfy({ id in keys.contains { key in key.id == id && key.kind != .workflow && key.stop == nil && key.mode == .managed } }) else {
                    throw Issue("Invalid workflow")
                }
            } else if !k.steps.isEmpty { throw Issue("Unexpected workflow steps") }
        }
    }
    public static func read(_ url: URL) throws -> Layout {
        let layout = try JSONDecoder().decode(Layout.self,from:boundedJSON(url))
        try layout.validate()
        return layout
    }
    public func write(to url: URL) throws {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        try encoder.encode(self).write(to:url,options:.atomic)
    }
    public func restored(bindings:[String:String], selected:Set<String>, into base:Catalog) throws -> Catalog {
        try validate()
        var result = base, mapped = [String:Tool]()
        var position = (base.defaultKeys.compactMap(\.position).max() ?? -1) + 1
        let order = keys.filter { selected.contains($0.id) }
        guard !order.isEmpty else { throw Issue("Select at least one key") }
        for k in order where k.kind != .workflow {
            guard let path = bindings[k.id+".target"],k.stop == nil || bindings[k.id+".stop"] != nil else { throw Issue("Bind files for " + k.title) }
            var request = Registration(path:path)
            request.kind = k.kind
            request.stop = k.stop.flatMap { bindings[$0] }
            if k.kind == .script { request.mode = k.mode }
            var tool = try request.tool()
            tool.note = ""
            mapped[k.id] = tool
        }
        for k in order where k.kind == .workflow {
            let steps = try k.steps.map { id -> UUID in
                guard let step = mapped[id],step.canBeStep else { throw Issue("Include all steps for " + k.title) }
                return step.id
            }
            mapped[k.id] = Tool.workflow(k.title,steps:steps,category:k.category)
        }
        var members = [UUID]()
        for k in order {
            guard var t = mapped[k.id] else { throw Issue("Missing key") }
            t.title = k.title; t.category = k.category
            t.keyTitle = k.caption; t.keySymbol = k.symbol; t.keyColor = k.color
            t.favorite = k.favorite && base.currentSpace == nil
            if k.favorite { members.append(t.id) }
            if t.favorite { t.position = position; position += 1 }
            guard result.insert([t],manual:true) == 1 else { throw Issue("Already registered: " + k.title) }
        }
        if base.currentSpace != nil { result.pin(members) }
        return result
    }
}

func boundedJSON(_ url: URL) throws -> Data {
    let a = try FileManager.default.attributesOfItem(atPath:url.path)
    guard a[.type] as? FileAttributeType == .typeRegular, (a[.size] as? NSNumber)?.intValue ?? .max <= 1_048_576 else { throw Issue("Expected JSON up to 1 MiB") }
    return try Data(contentsOf:url)
}
