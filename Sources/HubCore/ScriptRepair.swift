import Foundation

/// A proposed repair is held outside the library until all files have been shown and rechecked.
public struct ScriptRepair: Sendable {
    public let original: Tool
    public let candidate: Tool
    public let scripts: [Script]

    public init(_ tool:Tool, start:String, stop:String?, in catalog:Catalog) throws {
        guard tool.isScript, !tool.isArchived, catalog.items.contains(tool),
              (tool.stopPath == nil) == (stop == nil), start != stop else { throw Issue("请检查启动和停止文件。") }
        var draft = tool
        draft.path = start
        draft.stopPath = stop
        draft.stopIdentity = nil
        draft.approved = [:]
        draft.approvedSignals = nil
        draft.origins = draft.origins?.filter { draft.files.contains($0.key) }
        draft.background = draft.background?.filter { draft.files.contains($0.key) }
        try Self.checkPaths(draft,in:catalog)
        let files = try draft.files.map(Script.read)
        guard !Readiness.inspect(draft).preventsLaunch,
              draft.mode != .form || draft.inputPrompt(files) != nil else { throw Issue("所选文件无法按当前方式运行，请检查文件和权限。") }
        original = tool
        candidate = draft
        scripts = files
    }

    private static func checkPaths(_ tool:Tool,in catalog:Catalog) throws {
        let paths = tool.files.map { URL(fileURLWithPath:$0).standardizedFileURL.resolvingSymlinksInPath().path }
        guard Set(paths).count == paths.count,
              !catalog.items.contains(where:{ other in
                  other.id != tool.id && !other.isWorkflow && other.files.contains {
                      paths.contains(URL(fileURLWithPath:$0).standardizedFileURL.resolvingSymlinksInPath().path)
                  }
              }) else { throw Issue("路径已被使用") }
    }

    public func confirmed(in catalog:Catalog) throws -> Catalog {
        guard let i = catalog.items.firstIndex(of:original) else { throw Issue("文件已变更") }
        try Self.checkPaths(candidate,in:catalog)
        var approved = candidate
        approved.approved = Dictionary(uniqueKeysWithValues:scripts.map { ($0.path,$0.digest) })
        approved.approvedSignals = Set(scripts.flatMap(\.risks)).sorted()
        approved.baseline = ReviewBaseline(approved,scripts:scripts)
        _ = try Script.verified(approved)
        guard !Readiness.inspect(approved).preventsLaunch else { throw Issue("文件已变更") }
        var next = catalog
        next.items[i] = approved
        for index in next.items.indices where next.items[index].action?.steps.contains(approved.id) == true {
            next.items[index].approved = [:]
        }
        next.ignored.removeAll { approved.files.contains($0) }
        return next
    }
}
