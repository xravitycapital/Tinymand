import Foundation
import CoreServices

/// Counts accepted activity, independently of the bounded output log.
public struct Usage: Codable, Equatable, Sendable {
    public var starts = 0
    public var stops = 0
    public var last: Date?
    public var total: Int { starts + stops }
    public init() {}
    public mutating func add(_ action:Action,at date:Date) {
        if action == .stop { stops += 1 } else { starts += 1 }
        last = max(last ?? date,date)
    }
    public mutating func merge(_ other:Usage) {
        starts += other.starts; stops += other.stops
        last = [last,other.last].compactMap { $0 }.max()
    }
}

public extension Catalog {
    func usage(_ item:Tool) -> Usage { counts?[item.id.uuidString] ?? Usage() }
    mutating func initializeCounts() {
        guard counts == nil else { return }
        counts = [:]
        let ids = Set(items.map(\.id))
        // Earlier builds appended confirmation events for the same stop.
        let ignored: Set<String> = ["已关闭","已暂停","尚未确认关闭，请刷新状态或查看运行历史。","无法确认服务","未能执行","终端打开失败",
            "Stopped","Paused","Stop not confirmed. Refresh or check History.","Service not verified","Could not execute","Could not open Terminal"]
        for r in history where ids.contains(r.tool) && !ignored.contains(r.result) {
            counts?[r.tool.uuidString,default:Usage()].add(r.action,at:r.date)
        }
    }
    mutating func markUsed(_ item:Tool,_ action:Action,at time:Date = Date()) {
        initializeCounts()
        counts?[item.id.uuidString,default:Usage()].add(action,at:time)
    }
    func referenced(_ item:Tool) -> Bool {
        items.contains { $0.action?.steps.contains(item.id) == true }
    }
}
public enum Advice: Int, Sendable, CaseIterable {
    case missing, sameDirectory, legacy, installer, inactive, old, copy
    public var title: String {
        switch self {
        case .missing: "文件找不到"
        case .sameDirectory: "重复入口"
        case .legacy: "旧版入口"
        case .installer: "安装或验收"
        case .inactive: "很久没用"
        case .old: "创建较早"
        case .copy: "不同目录副本"
        }
    }
    public var explanation: String {
        switch self {
        case .missing: "文件可能移动了，或所在硬盘尚未连接。先确认位置，再决定是否收起。"
        case .sameDirectory: "同一文件夹里还有内容相同的入口。确认用途一致后，只留常用的那个即可。"
        case .legacy: "这个旧入口会转到同目录下的新脚本。确认新入口可用后，可以收起旧入口。"
        case .installer: "安装或验收完成后，通常不需要反复运行。需要时还可以恢复。"
        case .inactive: "至少 90 天没有新的使用记录。若不再常用，可以先收起。"
        case .old: "创建已满 90 天，暂时没有使用记录。旧工具也可能仍有用，建议先核对用途。"
        case .copy: "其他目录里有相同的脚本。它们可能打开不同项目，请先核对文件夹。"
        }
    }
}
public struct ToolFacts: Equatable, Sendable {
    public var created: Date?
    public var modified: Date?
    public var systemDate: Date?
    public var systemCount: Int?
    public var missing = false
    public var sameFolder: String?
    public var otherCopies = 0
    public var redirects: String?
    public var installer = false
    public var readiness = Readiness()
    public var clues = [Clue]()
    public var place: Place?
    public var assessment = ModeAssessment(.unknown,.uncertain)
    public var advice: ModeAdvice { assessment.kind }
    public init() {}
    public func last(_ usage:Usage) -> Date? { [usage.last,systemDate].compactMap { $0 }.max() }
    public func suggestion(usage:Usage, protected:Bool, now:Date = Date()) -> Advice? {
        if missing { return .missing }
        guard !protected else { return nil }
        if sameFolder != nil { return .sameDirectory }
        if redirects != nil { return .legacy }
        let cutoff = Calendar.current.date(byAdding:.day,value:-90,to:now) ?? now
        if let date = last(usage) { return date <= cutoff ? .inactive : nil }
        if installer { return .installer }
        if systemCount != nil { return nil }
        if otherCopies > 0 { return .copy }
        if let created,created <= cutoff { return .old }
        return nil
    }
    public static func collect(_ tools:[Tool],memory:FileMemory? = nil) -> [UUID:ToolFacts] {
        var results = [UUID:ToolFacts]()
        var groups = [String:[Tool]]()
        let scriptNames = Set(tools.filter { $0.isScript }.map(\.path))
        for t in tools {
            var f = ToolFacts()
            if t.isWorkflow { f.created = t.added; results[t.id] = f; continue }
            let url = URL(fileURLWithPath:t.path)
            let attrs = FileInfo(t.path)
            f.created = attrs.created
            f.modified = attrs.modified
            f.missing = t.files.contains { !FileManager.default.fileExists(atPath:$0) }
            if !f.missing, let md = MDItemCreate(kCFAllocatorDefault,t.path as CFString) {
                f.systemDate = MDItemCopyAttribute(md,kMDItemLastUsedDate) as? Date
                let count = MDItemCopyAttribute(md,"kMDItemUseCount" as CFString) as? NSNumber
                if let value = count?.intValue, value > 0 { f.systemCount = value }
            }
            if t.isScript, let known = memory?.study(t) {
                // Unchanged since last time. Only the dates and counts above are read again.
                f.assessment = known.facts.assessment; f.installer = known.facts.installer
                f.readiness = known.facts.readiness
                f.clues = known.facts.clues; f.place = known.facts.place
                groups[known.digest,default:[]].append(t)
            } else if t.isScript {
                let stamps = FileStamp.all(t.files)
                var digest = ""
                f.readiness = Readiness.inspect(t)
                if !f.missing, let scripts = try? t.files.map(Script.read) {
                    f.assessment = ModeAssessment.classify(scripts)
                    if f.advice == .inputForm && t.inputPrompt(scripts) == nil { f.assessment = ModeAssessment(.useTerminal,.interaction) }
                } else { f.assessment = ModeAssessment(.unknown,.missing) }
                let name = url.lastPathComponent
                f.installer = ["安装","验收","installer","install-"].contains { name.localizedCaseInsensitiveContains($0) } ||
                    t.path.contains("安装包") || t.path.contains("/install/")
                if !f.missing, let script = try? Script.read(t.path) {
                    groups[script.digest,default:[]].append(t)
                    digest = script.digest
                    f.clues = Clue.read(script.source)
                    f.place = Place(t.path)
                    if script.source.contains("已更名"), script.source.contains("exec ") {
                        let dir = url.deletingLastPathComponent()
                        f.redirects = scriptNames.sorted().first { path in
                            let target = URL(fileURLWithPath:path)
                            return path != t.path && target.deletingLastPathComponent() == dir && script.source.contains(target.lastPathComponent)
                        }
                        // Depends on the other tools too, so it is worked out each time.
                        digest = ""
                    }
                }
                if !digest.isEmpty, let stamps, FileStamp.all(t.files) == stamps { memory?.keep(t,stamps,f,digest) }
            }
            results[t.id] = f
        }
        for group in groups.values where group.count > 1 {
            let byRoot = Dictionary(grouping:group) { URL(fileURLWithPath:$0.path).deletingLastPathComponent().path }
            for peers in byRoot.values {
                let ranked = peers.sorted { a,b in
                    if a.isArchived != b.isArchived { return !a.isArchived }
                    if a.favorite != b.favorite { return a.favorite }
                    if a.isService != b.isService { return a.isService }
                    let da = results[a.id]?.created ?? .distantFuture, db = results[b.id]?.created ?? .distantFuture
                    if da != db { return da < db }
                    return a.path < b.path
                }
                guard let primary = ranked.first else { continue }
                for t in ranked {
                    if t.id != primary.id { results[t.id]?.sameFolder = primary.path }
                    results[t.id]?.otherCopies = group.count-peers.count
                }
            }
        }
        return results
    }
}

public enum DisplayNames {
    public static func cleaned(_ raw:String) -> String {
        var value = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.lowercased().hasSuffix(".command") { value = String(value.dropLast(8)) }
        for verb in ["启动","运行","打开"] where value.hasPrefix(verb) && value.count > verb.count+1 {
            value = String(value.dropFirst(verb.count)); break
        }
        value = value.replacingOccurrences(of:#"[_]+|\s*·\s*|\s+-\s+"#,with:" · ",options:.regularExpression)
        value = value.replacingOccurrences(of:#"([a-zA-Z0-9])([\p{Han}])"#,with:"$1 $2",options:.regularExpression)
        value = value.replacingOccurrences(of:#"([\p{Han}])([a-zA-Z0-9])"#,with:"$1 $2",options:.regularExpression)
        value = value.split(whereSeparator: \.isWhitespace).joined(separator:" ")
        return value.isEmpty ? raw : value
    }
    public static func suggestions(_ items:[Tool]) -> [UUID:String] {
        var result = [UUID:String]()
        var used = Set(items.map(\.title))
        for item in items where item.isScript {
            let base = cleaned(item.title)
            var proposed = base
            if (used.contains(base) && item.title != base) || items.contains(where:{ $0.id != item.id && $0.title == item.title }) {
                let directory = URL(fileURLWithPath:item.path).deletingLastPathComponent().lastPathComponent
                proposed = base + " · " + directory
            }
            if proposed == item.title { continue }
            var index = 2
            let initial = proposed
            while used.contains(proposed) { proposed = initial + " " + String(index); index += 1 }
            used.insert(proposed)
            result[item.id] = proposed
        }
        return result
    }
}
