import Foundation
import CryptoKit
import Darwin

/// Portable workspace. No serialized Tool, absolute bindings, approval, terminal log or conversation.
public struct ToolKit: Codable, Sendable, Identifiable {
    public static let fileExtension = "tinymandkit"
    public static let extensions = [fileExtension,"taprowkit"]
    public static func isKitURL(_ url:URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }
    public struct Attachment: Codable, Sendable {
        public let text:String
        public let sha256:String
        private enum CodingKeys:String,CodingKey { case text,sha256 }
        private let cache = Analysis()
        public init(_ text:String) {
            self.text = text
            sha256 = Self.digest(text)
        }
        private static func digest(_ text:String) -> String {
            SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
        }
        fileprivate struct Facts:Sendable {
            let valid:Bool
            let project:Bool
            let tools:[String]
        }
        // Only immutable text and checksum are serialized. Replacing either creates
        // a new attachment with an empty cache. Never accept a verdict from JSON.
        private final class Analysis:@unchecked Sendable {
            let lock = NSLock()
            var value:Facts?
        }
        fileprivate var facts:Facts {
            cache.lock.withLock {
                if let value = cache.value { return value }
                let valid = text.utf8.count <= 1_048_576 && text.hasPrefix("#!") &&
                    Self.digest(text) == sha256 && ToolKit.portable(text)
                let dependencies = valid ? ToolKit.knownTools.filter {
                    text.contains($0) && text.range(of:"\\b"+$0+"\\b",options:.regularExpression) != nil
                } : []
                let value = Facts(valid:valid,project:valid && ToolKit.hasRelativeFiles(text),tools:dependencies)
                cache.value = value
                return value
            }
        }
    }
    public var format = "taprow.kit"
    public var version = 1
    public var name:String
    public var about:String
    public var layout:Layout
    public var scripts:[String:Attachment]
    public var id:String { name }
    public static let limit = 8 * 1024 * 1024
    public var needsFiles:[Layout.Key] {
        layout.keys.filter { $0.kind != .workflow && scripts[$0.id+".target"] == nil }
    }
    private static let knownTools = ["python3","node","npm","brew","docker","git","uv","ffmpeg"]
    public var requiredTools:[String] {
        let found = Set(scripts.values.flatMap { $0.facts.tools })
        return Self.knownTools.filter(found.contains)
    }
    public static func needsInstall(_ tool: String) -> Bool {
        guard !tool.contains("/") else { return true }
        return !["/usr/bin","/bin","/opt/homebrew/bin","/usr/local/bin"].contains {
            FileManager.default.isExecutableFile(atPath:$0+"/"+tool)
        }
    }
    /// A guardrail for accidental sharing. A human still reviews every script included.
    private static let privatePaths = Pattern(#"(?i)/(?:Users|Volumes|private/var|home)/|file://|[\x{202a}-\x{202e}\x{2066}-\x{2069}\x{200b}]|\x00"#)
    private static let email = Pattern(#"(?i)[a-z0-9.+_-]{1,64}@[a-z0-9.-]{1,192}\.[a-z]{2,24}"#)
    private static let otherSecrets = Pattern(#"(?i)-----BEGIN [^\n]{0,80}PRIVATE KEY|(?:authorization\s*:\s*bearer|gh[pousr]_|github_pat_|sk-[a-z0-9_-]{12,}|AKIA[A-Z0-9]{16})|[?&](?:access_token|auth|key|signature)=|(?:token|passw(?:or)?d|secret|api[_-]?key|密钥|口令|密码|令牌)\s*[:=：]\s*\S"#)
    public static func portable(_ text:String) -> Bool {
        var columns = 0
        for byte in text.utf8 {
            columns = byte == 10 ? 0 : columns + 1
            if columns > 8192 { return false }
        }
        if text.contains("@") && email.found(in:text) { return false }
        return !privatePaths.found(in:text) && !otherSecrets.found(in:text) && !Excerpt.containsSensitive(text)
    }
    public static func hasRelativeFiles(_ text:String) -> Bool {
        text.range(of:#"(?m)(?:dirname|\$0|\$\{0:|(?:^|\s)(?:source|\.)\s+|\./|\b(?:python[0-9.]*|node|bash|zsh|sh|open)\s+["']?[^/\s][^\s]*\.(py|js|mjs|sh|html|command)\b)"#,options:.regularExpression) != nil
    }
    public var mayNeedProject:Bool { scripts.values.contains { $0.facts.project } }
    public static func validateLabels(_ item:Tool) throws {
        for (key,text) in [("title",item.title),("category",item.category),("caption",item.keyTitle ?? ""),("symbol",item.keySymbol ?? "")] {
            guard portable(text), text.count <= 160, !text.contains("/"), !text.contains("\\"), !text.contains(where:{$0.isNewline}) else {
                throw Issue("Check " + key + " · " + String(Excerpt.redact(item.title).prefix(55)))
            }
        }
    }
    public static func payload(_ t: Tool) throws -> [Attachment] {
        guard t.isScript else { throw Issue("只能附带已确认的脚本。") }
        let verified = try Script.verified(t)
        return try verified.map { script in
            let payload = Attachment(script.source)
            guard script.executable,payload.facts.valid else {
                throw Issue("脚本含本机路径、敏感信息或缺少解释器，请仅分享按键。")
            }
            return payload
        }
    }

    public init(catalog:Catalog, selection:[UUID], name:String, about:String = "", include:Set<UUID> = []) throws {
        guard (1...100).contains(selection.count),Set(selection).count == selection.count else { throw Issue("请选择 1 到 100 个工具。") }
        var draft = catalog
        draft.activeSpace = nil
        let ranks = Dictionary(uniqueKeysWithValues:selection.enumerated().map { ($1,$0) })
        for i in draft.items.indices {
            let position = ranks[draft.items[i].id]
            draft.items[i].favorite = position != nil
            draft.items[i].position = position
        }
        guard draft.pinned.count == selection.count else { throw Issue("工具已变更，请重新选择。") }
        self.name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        self.about = about.trimmingCharacters(in:.whitespacesAndNewlines)
        let linked = Set(draft.pinned.flatMap { $0.action?.steps ?? [] })
        for t in draft.items where t.favorite || linked.contains(t.id) { try Self.validateLabels(t) }
        self.layout = try Layout(draft,onlyFavorites:true)
        self.scripts = [:]
        let deps = Set(draft.pinned.flatMap { $0.action?.steps ?? [] })
        let ordered = draft.pinned + draft.items.filter { !$0.isArchived && !$0.favorite && deps.contains($0.id) }
        guard include.isSubset(of:Set(ordered.map(\.id))),ordered.count == layout.keys.count else { throw Issue("工具已变更，请重新选择。") }
        for (key,t) in zip(layout.keys,ordered) where include.contains(t.id) {
            let contents: [Attachment]
            do { contents = try Self.payload(t) } catch { throw Issue(t.title + " · " + error.localizedDescription) }
            scripts[key.id+".target"] = contents[0]
            if let stop = key.stop { scripts[stop] = contents[1] }
        }
        try validate()
    }
    public func validate() throws {
        try layout.validate()
        guard format == "taprow.kit", version == 1, layout.keys.count <= 200,layout.keys.contains(where: \.favorite),
              !name.isEmpty,name.count <= 30,!name.contains("/"),!name.contains("\\"),!name.contains(where:\.isNewline),
              about.count <= 1200,Self.portable(name),Self.portable(about) else { throw Issue("工具包名称、说明或版本无效。") }
        guard !layout.keys.contains(where: { $0.kind == .workflow && !$0.favorite }) else { throw Issue("工具包中有无效条目。") }
        var allowed = Set<String>()
        for key in layout.keys {
            guard [key.title,key.category,key.caption ?? "",key.symbol ?? ""].allSatisfy({Self.portable($0) && !$0.contains(where: { $0.isNewline })}),
                  key.kind == .script || (key.stop == nil && key.mode == .managed),
                  !(key.mode == .form && key.stop != nil) else { throw Issue("工具包中有无效条目。") }
            if key.kind == .script,let token = key.target {
                allowed.insert(token)
                if let stop = key.stop {
                    allowed.insert(stop)
                    guard (scripts[token] == nil) == (scripts[stop] == nil) else { throw Issue("请同时提供启动和关闭脚本。") }
                }
            }
        }
        guard Set(scripts.keys).isSubset(of:allowed) else { throw Issue("工具包中有无效条目。") }
        let files = Array(scripts.values)
        let total = files.reduce(0) { $0 + $1.text.utf8.count }
        guard total <= Self.limit, files.allSatisfy({ $0.text.utf8.count <= 1_048_576 }) else {
            throw Issue("附件校验失败，请向分享者重新获取。")
        }
        if total > 512 * 1024 && files.count > 1 {
            DispatchQueue.concurrentPerform(iterations:files.count) { index in _ = files[index].facts }
        }
        guard files.allSatisfy({ $0.facts.valid }) else { throw Issue("附件校验失败，请向分享者重新获取。") }
    }
    public static func read(_ url:URL) throws -> ToolKit {
        let info = try FileManager.default.attributesOfItem(atPath:url.path)
        guard info[.type] as? FileAttributeType == .typeRegular,
              (info[.size] as? NSNumber)?.intValue ?? .max <= limit else { throw Issue("工具包不能超过 8 MB。") }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount:limit+1),data.count <= limit else { throw Issue("工具包不能超过 8 MB。") }
        let kit = try JSONDecoder().decode(Self.self,from:data)
        try kit.validate()
        return kit
    }
    public func write(to url:URL) throws {
        try validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.limit else { throw Issue("工具包不能超过 8 MB。") }
        try bytes.write(to:url,options:.atomic)
    }
    /// Always use generated paths in a newly created private directory. A receiver can
    /// choose local files instead of installing enclosed scripts.
    public func installing(into base:Catalog, in root:URL, bindings:[String:String],
                           spaceName:String, useScripts:Bool, approvedConversions:Set<UUID> = [], approvedUncertain:Set<String> = [],
                           expectedReuse:Reuse? = nil, anotherSpace:Bool = false,
                           save:(Catalog)throws->Void) throws -> Catalog {
        try validate()
        let existing = reuse(in:base,root:root,bindings:bindings,useScripts:useScripts)
        if let expectedReuse, existing != expectedReuse { throw Issue("本机工具已变化，请重新预览工具包。") }
        if !anotherSpace, let space = existing.workspace {
            var result = base
            result.selectSpace(space.id)
            try save(result)
            return result
        }
        // Re-assess each new step, even without a preview. Existing steps retain their local checks.
        let steps = Set(layout.keys.flatMap(\.steps))
        for key in layout.keys where steps.contains(key.id) && key.kind == .script {
            if let token = key.target, existing.files[token] != nil { continue }
            switch bindingConflict(for:key,in:base,bindings:bindings,useScripts:useScripts) {
            case .uncertain(_,_,let signature) where approvedUncertain.contains(signature): break
            case .requiresBackground(let t) where approvedConversions.contains(t.id): break
            case .none: break
            default: throw Issue("Background required · " + key.title)
            }
        }
        let fm = FileManager.default
        let folder = root.appendingPathComponent(UUID().uuidString,isDirectory:true)
        var created = false, committed = false, local = bindings
        defer { if created && !committed { try? fm.removeItem(at:folder) } }
        local.merge(existing.files) { _,matched in matched }
        if useScripts && existing.files.count < scripts.count {
            try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            guard try fm.attributesOfItem(atPath:root.path)[.type] as? FileAttributeType == .typeDirectory else { throw Issue("目标目录不可用。") }
            try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            created = true
            for (key,attachment) in scripts where existing.files[key] == nil {
                let destination = folder.appendingPathComponent(key+".command")
                try Data(attachment.text.utf8).write(to:destination,options:.withoutOverwriting)
                try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:destination.path)
                local[key] = destination.standardizedFileURL.path
            }
        }
        // Decode into a fresh library first, without changing the recipient's tools.
        let incoming = try layout.restored(bindings:local,selected:Set(layout.keys.map(\.id)),into:Catalog())
        var result = base, lookup = [UUID:UUID]()
        let usedAsSteps = Set(incoming.items.flatMap { $0.action?.steps ?? [] })
        for var t in incoming.items where !t.isWorkflow {
            if let existing = base.items.first(where:{ $0.files == t.files && $0.kind == t.kind && !$0.isArchived }) {
                if usedAsSteps.contains(t.id) && !existing.canBeStep {
                    guard existing.isScript, existing.mode == .terminal, !existing.isService,
                          approvedConversions.contains(existing.id),
                          let i = result.items.firstIndex(where: { $0.id == existing.id }) else {
                        throw Issue("Background required · " + existing.title)
                    }
                    result.items[i].mode = .managed
                    result.items[i].approved = [:]
                    result.items[i].approvedSignals = nil
                }
                lookup[t.id] = existing.id
            } else {
                t.favorite = false; t.position = nil
                if created && t.isScript && URL(fileURLWithPath:t.path).deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path {
                    t.importedKitName = name
                }
                if let conflict = base.items.first(where:{ !Set(t.files).isDisjoint(with:$0.files) }) {
                    throw Issue((conflict.isArchived ? "Restore first · " : "Conflicting tool · ") + conflict.title)
                }
                guard result.insert([t],manual:true) == 1 else { throw Issue("已有不同配置，请换一个文件。") }
                lookup[t.id] = t.id
            }
        }
        let flowKeys = layout.keys.filter { $0.kind == .workflow }
        let flows = incoming.items.filter { $0.isWorkflow }
        guard flowKeys.count == flows.count else { throw Issue("工作流无效") }
        for (key, original) in zip(flowKeys,flows) {
            var flow = original
            let ids = try (flow.action?.steps ?? []).map { id -> UUID in
                guard let mapped = lookup[id] else { throw Issue("步骤缺失") }
                return mapped
            }
            flow.action = ToolAction(.workflow,steps:ids)
            flow.favorite = false; flow.position = nil
            _ = try result.plan(for:flow)
            if let reused = existing.ids[key.id], base.items.contains(where:{ $0.id == reused && $0.action?.steps == ids }) {
                lookup[flow.id] = reused
                continue
            }
            guard result.insert([flow],manual:true) == 1 else { throw Issue("工作流无效") }
            lookup[flow.id] = flow.id
        }
        let members = incoming.defaultKeys.compactMap { lookup[$0.id] }
        guard members.count == incoming.defaultKeys.count else { throw Issue("工具包中有无效条目。") }
        try result.updateSpace(id:nil,name:spaceName,members:members)
        try save(result)
        committed = true
        return result
    }
}

public extension ToolKit {
    enum Conflict: Equatable {
        case archived(String), different(String), requiresBackground(Tool), invalidStep(String), repeated(String)
        case uncertain(String, UUID?, String)
    }
    func bindingConflict(for key:Layout.Key, in base:Catalog, bindings:[String:String], useScripts:Bool) -> Conflict? {
        guard let token = key.target else { return nil }
        let workflowScript = key.kind == .script && layout.keys.contains { $0.steps.contains(key.id) }
        if useScripts, let attachment = scripts[token] {
            guard workflowScript else { return nil }
            let script = Script.describe(path:"/" + token + ".command",source:attachment.text,executable:true)
            return assess(script,key:key,existing:nil)
        }
        guard let path = bindings[token] else { return nil }
        let values = [path,key.stop.flatMap { bindings[$0] }].compactMap { $0 }
        if let other = layout.keys.first(where: { candidate in
            guard candidate.id != key.id else { return false }
            return [candidate.target,candidate.stop].compactMap { $0 }.contains { s in
                !(useScripts && scripts[s] != nil) && bindings[s].map(values.contains) == true
            }
        }) { return .repeated(other.title) }
        if let existing = base.items.first(where:{ !Set($0.files).isDisjoint(with:values) }) {
            if existing.isArchived { return .archived(existing.title) }
            if key.stop != nil && values.count < 2 { return nil }
            if existing.files != values || existing.kind != key.kind { return .different(existing.title) }
            guard workflowScript else { return nil }
            guard !existing.isService, existing.mode != .form, let script = try? Script.read(path) else { return .invalidStep(existing.title) }
            return assess(script,key:key,existing:existing)
        }
        if workflowScript {
            guard let script = try? Script.read(path) else { return .invalidStep(key.title) }
            return assess(script,key:key,existing:nil)
        }
        return nil
    }

    private func assess(_ script:Script,key:Layout.Key,existing:Tool?) -> Conflict? {
        let advice = ModeAssessment.classify([script])
        let title = existing?.title ?? key.title
        let change = existing.flatMap { $0.mode == .terminal ? $0 : nil }
        if advice.kind == .canRunQuietly { return change.map(Conflict.requiresBackground) }
        guard advice.reason == .uncertain else { return .invalidStep(title) }
        if existing?.canBeStep == true { return nil }
        let signature = [key.id,change?.id.uuidString ?? "",script.path,script.digest].joined(separator:"|")
        return .uncertain(title,change?.id,signature)
    }
}
