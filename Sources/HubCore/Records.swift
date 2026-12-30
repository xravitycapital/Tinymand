import Foundation
import SQLite3

/// A file whose past is being looked up.
public struct Subject: Sendable {
    public let path: String
    public let born: Date
    public let changed: Date
    public let link: Conversation?
    public var name: String { URL(fileURLWithPath:path).lastPathComponent }
    public init?(_ path: String, link: Conversation? = nil) {
        let info = FileInfo(path)
        guard let born = info.created ?? info.modified else { return nil }
        self.path = path; self.born = born; self.changed = info.modified ?? born
        self.link = link.flatMap { $0.isEmpty ? nil : $0 }
    }
    static let slack: TimeInterval = 180
    func near(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSince(born)) <= Self.slack } ?? false }
    /// Later clean-up chats also name old files. Only a mention around the file's first day counts.
    func contemporary(_ date: Date?) -> Bool { date.map { $0 > born.addingTimeInterval(-86_400) && $0 < born.addingTimeInterval(2*86_400) } ?? false }
}
/// One conversation that may explain a file. Higher scores are stronger evidence.
public struct Trace: Sendable {
    public var past: Background
    public var score: Int
    static func judge(_ subject: Subject, writes path: String?, adds: Bool, command: String?, at date: Date?) -> (Background.Evidence,Int)? {
        if let path, same(path,subject.path) { return adds ? (.created,subject.near(date) ? 105 : 94) : (.changed,68) }
        // A command mentioning a name is not evidence of a write. Structured
        // relative paths are resolved against the recorded working directory.
        if let command, subject.near(date),
           command.range(of:#"(?:^|\s)>{1,2}\s*["']?"# + NSRegularExpression.escapedPattern(for:subject.path) + #"(?=$|[\s"';|])"#,options:.regularExpression) != nil {
            return (.changed,62)
        }
        if let command, subject.contemporary(date),
           command.range(of:#"(?<![^\s"'>=])"# + NSRegularExpression.escapedPattern(for:subject.path) + #"(?=$|[\s"';|])"#, options:.regularExpression) != nil {
            return (.mentioned,30)
        }
        return nil
    }
    private static func same(_ a: String, _ b: String) -> Bool {
        a.precomposedStringWithCanonicalMapping == b.precomposedStringWithCanonicalMapping
    }
}
/// Local records of one assistant. To support another assistant, add a type and list it in Tracer.
public protocol ChatRecords: Sendable {
    var name: String { get }
    var isPresent: Bool { get }
    func traces(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:[Trace]]
}
/// Looks files up in every supported record. Read-only, local, and it never runs or uploads anything.
public struct Tracer: Sendable {
    public var records: [any ChatRecords]
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, environment:[String:String] = [:]) {
        let locations = AssistantProjects(home:home,environment:environment)
        records = [CodexRecords(root:locations.codex),ClaudeRecords(roots:locations),CursorRecords(home:home),
                   OpenCodeRecords(base:locations.openCode),LocalSessions(roots:locations)]
    }
    public init(records: [any ChatRecords]) { self.records = records }
    public var available: [String] { records.filter {
        if let sessions = $0 as? LocalSessions { return AssistantProjects.directory(sessions.roots.deepSeek.appendingPathComponent("sessions").path) }
        return $0.isPresent
    }.map(\.name) }
    /// Every subject gets an answer, including “not found”. An interrupted search returns only what it has.
    public func search(_ subjects: [Subject]) -> [String:Background] {
        // The sources run on their own threads, where the task's cancelled state is not visible.
        withUnsafeCurrentTask { task in
            let task = Handle(task:task)
            return search(subjects,stop:{ task.task?.isCancelled ?? false })
        }
    }
    private struct Handle: @unchecked Sendable { let task: UnsafeCurrentTask? }
    public func search(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:Background] {
        var all = [String:[Trace]]()
        let present = records.filter(\.isPresent), lock = NSLock()
        DispatchQueue.concurrentPerform(iterations:present.count) { i in
            guard !stop() else { return }
            let found = present[i].traces(subjects,stop:stop)
            lock.lock(); all.merge(found) { $0 + $1 }; lock.unlock()
        }
        let complete = !stop()
        var result = [String:Background]()
        for subject in subjects {
            let ranked = (all[subject.path] ?? []).sorted {
                $0.score != $1.score ? $0.score > $1.score :
                abs(($0.past.date ?? .distantPast).timeIntervalSince(subject.born)) < abs(($1.past.date ?? .distantPast).timeIntervalSince(subject.born))
            }
            if let link = subject.link {
                // The user's choice wins. Records only fill in the details of that same conversation.
                var past = ranked.first { !link.thread.isEmpty && $0.past.source == link.client.rawValue && $0.past.thread.caseInsensitiveCompare(link.thread) == .orderedSame }?.past ?? Background(source:link.client.rawValue,thread:link.thread,evidence:.linked)
                if !link.title.isEmpty { past.title = link.title }
                past.source = link.client.rawValue
                if past.found && complete { result[subject.path] = past }
            } else if let best = ranked.first {
                var past = best.past
                if Excerpt.containsSensitive(past.title) { past.title = "" }
                else { past.title = Excerpt.clean(past.title,limit:100) ?? "" }
                result[subject.path] = past
            }
            else if complete { result[subject.path] = Background(evidence:.none) }
        }
        return result
    }
}

// MARK: - SQLite

/// A minimal reader. It opens other apps' databases strictly read-only.
final class ReadOnlyDatabase {
    private var handle: OpaquePointer?
    init?(_ url: URL) {
        let path = url.path
        var info = stat()
        guard lstat(path,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_flags & UInt32(SF_DATALESS) == 0, AssistantProjects.directory(url.deletingLastPathComponent().path) else { return nil }
        // No shared-memory sidecars, even if the producer is using WAL.
        guard sqlite3_open_v2(url.absoluteString+"?mode=ro&immutable=1",&handle,SQLITE_OPEN_READONLY | SQLITE_OPEN_URI,nil) == SQLITE_OK,
              sqlite3_exec(handle,"PRAGMA trusted_schema=OFF",nil,nil,nil) == SQLITE_OK,
              sqlite3_exec(handle,"select 1 from sqlite_master limit 1",nil,nil,nil) == SQLITE_OK else {
            sqlite3_close(handle); handle = nil; return nil
        }
        sqlite3_limit(handle,SQLITE_LIMIT_LENGTH,2 * 1024 * 1024)
        sqlite3_busy_timeout(handle,400)
    }
    deinit { sqlite3_close(handle) }
    /// Returns nil when the layout is not the expected one, so an unknown version is skipped instead of misread.
    func rows(_ sql: String, _ values: [Any] = []) -> [[String]]? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle,sql,-1,&statement,nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        for (i,value) in values.enumerated() {
            if let number = value as? Int64 { sqlite3_bind_int64(statement,Int32(i+1),number) }
            else { sqlite3_bind_text(statement,Int32(i+1),String(describing:value),-1,copy) }
        }
        var result = [[String]](), left = 24 * LocalHistory.mib
        while sqlite3_step(statement) == SQLITE_ROW {
            for column in 0..<sqlite3_column_count(statement) { left -= Int(sqlite3_column_bytes(statement,column)) }
            if left < 0 { break }
            result.append((0..<sqlite3_column_count(statement)).map { sqlite3_column_text(statement,$0).map { String(cString:$0) } ?? "" })
        }
        return result
    }
    /// Newest numbered file, such as state_5.sqlite.
    static func latest(_ prefix: String, in folder: URL) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []
        func number(_ name: String) -> Int? {
            guard name.hasPrefix(prefix + "_"), name.hasSuffix(".sqlite") else { return nil }
            return Int(name.dropFirst(prefix.count + 1).dropLast(7))
        }
        return names.compactMap { name in number(name).map { ($0,name) } }.max { $0.0 < $1.0 }.map { folder.appendingPathComponent($0.1) }
    }
}
private func object(_ text: String) -> [String:Any] { (try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any] ?? [:] }
private func plain(_ content: Any?) -> String {
    if let text = content as? String { return text }
    return (content as? [[String:Any]] ?? []).filter { ($0["type"] as? String ?? "text").hasSuffix("text") }.compactMap { $0["text"] as? String }.joined(separator:"\n")
}
private func date(ms: String) -> Date? { Double(ms).flatMap { $0 > 0 ? Date(timeIntervalSince1970:$0/1000) : nil } }

extension Data {
    func holds(_ needle: Data) -> Bool {
        withUnsafeBytes { a in needle.withUnsafeBytes { b in
            guard let p = a.baseAddress, let q = b.baseAddress else { return false }
            return memmem(p,a.count,q,b.count) != nil
        } }
    }
    func lineEnd(from start: Index) -> Index {
        withUnsafeBytes { a in
            guard let p = a.baseAddress, let hit = memchr(p + (start - startIndex),10,endIndex - start) else { return endIndex }
            return startIndex + (UnsafeRawPointer(hit) - p)
        }
    }
}

// MARK: - Codex

/// Uses Codex's own index, so only conversations active when the file appeared are opened.
public struct CodexRecords: ChatRecords {
    public let name = "Codex"
    let folder: URL
    public init(home: URL) { folder = home.appendingPathComponent(".codex") }
    init(root:URL) { folder = root }
    public var isPresent: Bool { ReadOnlyDatabase.latest("state",in:folder) != nil }
    private struct Thread { var id, title, cwd, parent, first: String }

    public func traces(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:[Trace]] {
        guard let index = ReadOnlyDatabase.latest("state",in:folder).flatMap(ReadOnlyDatabase.init) else { return [:] }
        let history = ReadOnlyDatabase.latest("thread_history",in:folder).flatMap(ReadOnlyDatabase.init)
        let titles = names()
        func thread(_ row: [String]) -> Thread {
            Thread(id:row[0],title:row[1].isEmpty ? titles[row[0]] ?? Excerpt.clean(row[2],limit:40) ?? "" : row[1],cwd:row[3],parent:parent(row[4]),first:row[5])
        }
        func threads(_ filter: String, _ values: [Any]) -> [Thread] {
            let rows = index.rows("select id,ifnull(name,''),title,cwd,source,first_user_message from threads where " + filter,values)
                ?? index.rows("select id,'',title,cwd,source,first_user_message from threads where " + filter,values) ?? []
            return rows.map(thread)
        }
        // Files made in the same conversation share one read of its history.
        var pools = [String:Thread](), wanted = [String:[Subject]]()
        for subject in subjects where !stop() {
            let slack = Int64(Subject.slack), born = Int64(subject.born.timeIntervalSince1970), changed = Int64(subject.changed.timeIntervalSince1970)
            var pool = threads("(created_at<=?1 and updated_at>=?2) or (created_at<=?3 and updated_at>=?4)",[born+slack,born-slack,changed+slack,changed-slack])
            if let id = subject.link?.thread.lowercased(), subject.link?.client == .codex, !id.isEmpty, !pool.contains(where:{ $0.id == id }) {
                pool += threads("id=?1",[id])
            }
            for item in pool { pools[item.id] = item; wanted[item.id,default:[]].append(subject) }
        }
        var result = [String:[Trace]]()
        for (id,group) in wanted where !stop() {
            guard let item = pools[id] else { continue }
            let hits = history.map { best(group,item,$0) } ?? [:]
            for subject in group {
                guard let hit = hits[subject.path] else {
                    if item.id == subject.link?.thread.lowercased() {
                        result[subject.path,default:[]].append(Trace(past:Background(source:name,thread:item.id,title:item.title,ask:Excerpt.clean(item.first),evidence:.linked),score:10))
                    }
                    continue
                }
                // A helper's work belongs to the conversation the user can open.
                let owner = item.parent.isEmpty ? item : threads("id=?1",[item.parent]).first ?? item
                let when = Int64((hit.date ?? .distantPast).timeIntervalSince1970*1000)
                let limit = owner.id == item.id ? "rollout_ordinal<=?2" : "created_at_ms<=?2"
                let asks = history?.rows("select item_json from thread_items where thread_id=?1 and item_type='userMessage' and \(limit) order by rollout_ordinal desc limit 8",
                                         [owner.id,owner.id == item.id ? hit.order : when]) ?? []
                let replies = history?.rows("select item_json from thread_items where thread_id=?1 and item_type='agentMessage' and created_at_ms>=?2 and instr(item_json,?3) order by rollout_ordinal limit 40",
                                            [owner.id,when,subject.name]) ?? []
                let past = Background(source:name,thread:owner.id,title:owner.title,
                                      ask:Excerpt.ask(asks.map { plain(object($0[0])["content"]) },about:subject.name) ?? Excerpt.clean(owner.first),
                                      told:Excerpt.told(replies.map { object($0[0])["text"] as? String ?? "" },about:subject.name),date:hit.date,evidence:hit.evidence)
                result[subject.path,default:[]].append(Trace(past:past,score:hit.score - (item.parent.isEmpty ? 0 : 1)))
            }
        }
        // A working directory alone is a project suggestion, never a file match.
        return result
    }
    private typealias Hit = (evidence:Background.Evidence,score:Int,order:Int64,date:Date?)
    private func best(_ group: [Subject], _ item: Thread, _ history: ReadOnlyDatabase) -> [String:Hit] {
        var best = [String:Hit]()
        let names = Array(Set(group.map(\.name))).sorted()
        // SQLite limits how many values one query takes.
        for start in stride(from:0,to:names.count,by:200) {
            let some = Array(names[start..<min(start+200,names.count)])
            let match = some.indices.map { "instr(item_json,?\($0+2))" }.joined(separator:" or ")
            let rows = history.rows("select rollout_ordinal,created_at_ms,item_type,item_json from thread_items where thread_id=?1 and item_type in ('fileChange','commandExecution') and (\(match)) order by rollout_ordinal limit 2000",[item.id] + some) ?? []
            for row in rows {
                let body = object(row[3]), when = date(ms:row[1]), files = row[2] == "fileChange"
                let changes = files ? body["changes"] as? [[String:Any]] ?? [] : [], command = files ? nil : body["command"] as? String
                for subject in group {
                    var verdicts = changes.compactMap {
                        (($0["kind"] as? [String:Any])?["type"] as? String) == "delete" ? nil :
                            Trace.judge(subject,writes:AssistantIndex.resolve($0["path"] as? String ?? "",cwd:item.cwd),adds:($0["kind"] as? [String:Any])?["type"] as? String == "add",command:nil,at:when)
                    }
                    if let command, let v = Trace.judge(subject,writes:nil,adds:false,command:command,at:when) { verdicts.append(v) }
                    for (evidence,score) in verdicts where score > best[subject.path]?.score ?? 0 {
                        best[subject.path] = (evidence,score,Int64(row[0]) ?? 0,when)
                    }
                }
            }
        }
        return best
    }
    private func parent(_ source: String) -> String {
        guard source.hasPrefix("{"), let range = source.range(of:#"(?<="parent_thread_id":")[0-9a-fA-F-]{36}"#,options:.regularExpression) else { return "" }
        return source[range].lowercased()
    }
    private func names() -> [String:String] {
        guard let data = LocalHistory.read(folder.appendingPathComponent("session_index.jsonl")) else { return [:] }
        let text = String(decoding:data,as:UTF8.self)
        var result = [String:String]()
        for line in text.split(separator:"\n") where line.utf8.count <= LocalHistory.mib {
            let row = object(String(line))
            if let id = row["id"] as? String, let title = row["thread_name"] as? String, !title.isEmpty { result[id] = title }
        }
        return result
    }
}

// MARK: - Claude Code and Cursor

/// One JSON object per line. Files that never mention a wanted name are skipped without being parsed.
struct Transcripts {
    struct Session { var id: String; var file: URL; var owner: URL? }
    let source: String
    let title: (String) -> String?
    func traces(_ files: [Session], _ subjects: [Subject], stop: () -> Bool) -> [String:[Trace]] {
        var result = [String:[Trace]]()
        // Most records never name a script, so one quick look for the endings rules them out.
        let endings = Set(subjects.map { ending($0.name) })
        var remaining = 96 * LocalHistory.mib
        for file in files {
            if stop() || remaining <= 0 { break }
            guard let data = LocalHistory.read(file.file,limit:remaining) else { continue }
            remaining -= data.count
            let linked = subjects.filter { $0.link.map { $0.thread.caseInsensitiveCompare(file.id) == .orderedSame } ?? false }
            let present = endings.filter { data.holds($0) }
            let wanted = present.isEmpty ? [] : subjects.filter { present.contains(ending($0.name)) && data.holds(Data($0.name.utf8)) }
            guard !wanted.isEmpty || (!linked.isEmpty && file.owner == nil) else { continue }
            let log = read(data,Set(wanted.map(\.name)))
            for subject in Set((wanted + linked).map(\.path)).compactMap({ path in subjects.first { $0.path == path } }) {
                var best: (Background.Evidence,Int,Int,Date?)?
                for act in log.acts {
                    guard let (evidence,score) = Trace.judge(subject,writes:act.path,adds:act.adds,command:act.command,at:act.date ?? (act.path == nil ? nil : subject.born)),
                          score > best?.1 ?? 0 else { continue }
                    best = (evidence,score,act.order,act.date)
                }
                // Only the main conversation holds the user's own words.
                let main = file.owner.flatMap { LocalHistory.read($0,limit:remaining) }.map { remaining -= $0.count; return read($0,[]) } ?? log
                let name = title(file.id) ?? main.title ?? main.asks.first.flatMap { Excerpt.clean($0.text,limit:40) } ?? ""
                if let best {
                    let asks = main.asks.filter { file.owner == nil ? $0.order <= best.2 : ($0.date ?? .distantPast) <= (best.3 ?? .distantFuture) }.reversed().prefix(8).map(\.text)
                    let replies = log.replies.filter { $0.order >= best.2 }.map(\.text)
                    result[subject.path,default:[]].append(Trace(past:Background(source:source,thread:file.id,title:name,ask:Excerpt.ask(Array(asks),about:subject.name),
                        told:Excerpt.told(replies,about:subject.name),date:best.3 ?? subject.born,evidence:best.0),score:best.1 - (file.owner == nil ? 0 : 1)))
                } else if linked.contains(where:{ $0.path == subject.path }) && file.owner == nil {
                    result[subject.path,default:[]].append(Trace(past:Background(source:source,thread:file.id,title:name,ask:main.asks.first.flatMap { Excerpt.clean($0.text) },evidence:.linked),score:10))
                }
            }
        }
        return result
    }
    private func ending(_ name: String) -> Data {
        let kind = URL(fileURLWithPath:name).pathExtension
        return Data((kind.isEmpty ? name : "." + kind).utf8)
    }
    private struct Line { var order: Int; var date: Date?; var text: String }
    private struct Act { var order: Int; var date: Date?; var path: String?; var adds: Bool; var command: String? }
    private struct Log { var acts = [Act](), asks = [Line](), replies = [Line](), title: String? }
    private func read(_ data: Data, _ names: Set<String>) -> Log {
        var log = Log(), order = 0
        let stamp = ISO8601DateFormatter(); stamp.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let keys = names.map { Data($0.utf8) }, endings = Set(names.map(ending)), user = Data(#""role":"user""#.utf8), result = Data(#""tool_result""#.utf8), titles = Data(#"-title""#.utf8)
        var start = data.startIndex
        while start < data.endIndex {
            let end = data.lineEnd(from:start)
            let line = data[start..<end]
            start = end < data.endIndex ? data.index(after:end) : end
            if line.count > LocalHistory.mib { continue }
            order += 1
            let named = endings.contains { line.holds($0) } && keys.contains { line.holds($0) }
            let head = line.prefix(1200)
            guard named || line.prefix(200).holds(titles) || (head.holds(user) && !head.holds(result)),
                  let row = (try? JSONSerialization.jsonObject(with:line)) as? [String:Any] else { continue }
            if let title = row["customTitle"] as? String ?? row["aiTitle"] as? String, !title.isEmpty { log.title = title; continue }
            guard let message = row["message"] as? [String:Any], row["isMeta"] as? Bool != true, let role = message["role"] as? String ?? row["role"] as? String,
                  ["user","assistant"].contains(row["type"] as? String ?? role) else { continue }
            let when = (row["timestamp"] as? String).flatMap(stamp.date)
            if role == "user" {
                let text = plain(message["content"])
                if !text.isEmpty { log.asks.append(Line(order:order,date:when,text:text)) }
                continue
            }
            for part in message["content"] as? [[String:Any]] ?? [] {
                if part["type"] as? String == "text", let text = part["text"] as? String { log.replies.append(Line(order:order,date:when,text:text)) }
                guard part["type"] as? String == "tool_use", let input = part["input"] as? [String:Any] else { continue }
                let tool = (part["name"] as? String ?? "").lowercased()
                if ["write","edit","multiedit","strreplace"].contains(tool) {
                    log.acts.append(Act(order:order,date:when,path:input["file_path"] as? String ?? input["path"] as? String,adds:tool == "write",command:nil))
                } else if ["bash","shell"].contains(tool) {
                    log.acts.append(Act(order:order,date:when,path:nil,adds:false,command:input["command"] as? String))
                }
            }
        }
        return log
    }
    static func files(_ folder: URL, since: Date, stop:() -> Bool, cursor:Bool = false) -> [URL] {
        LocalHistory.recent(folder,since:since,stop:stop) { $0.pathExtension == "jsonl" && (!cursor || $0.path.contains("/agent-transcripts/")) }
    }
}
public struct ClaudeRecords: ChatRecords {
    public let name = "Claude"
    let folder: URL, desktop: URL
    public init(home: URL) { self.init(roots:AssistantProjects(home:home)) }
    init(roots:AssistantProjects) {
        let home = roots.home
        folder = roots.claude.appendingPathComponent("projects")
        desktop = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
    }
    public var isPresent: Bool { FileManager.default.fileExists(atPath:folder.path) }
    public func traces(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:[Trace]] {
        guard let first = subjects.map(\.born).min() else { return [:] }
        // A linked conversation may have ended before a copied file appeared.
        let since = subjects.contains { $0.link?.client == .claude } ? .distantPast : first.addingTimeInterval(-86_400)
        let sessions = Transcripts.files(folder,since:since,stop:stop).map { file -> Transcripts.Session in
            let parts = file.pathComponents
            guard let i = parts.lastIndex(of:"subagents"), i > 0 else { return .init(id:file.deletingPathExtension().lastPathComponent,file:file,owner:nil) }
            let main = URL(fileURLWithPath:NSString.path(withComponents:Array(parts[..<i])) + ".jsonl")
            return .init(id:parts[i-1],file:file,owner:main)
        }
        let known = titles(stop)
        return Transcripts(source:name,title:{ known[$0] }).traces(sessions,subjects,stop:stop)
    }
    private func titles(_ stop:() -> Bool) -> [String:String] {
        let walk = LocalHistory.recent(desktop,stop:stop) { $0.pathExtension == "json" }
        var result = [String:String]()
        for file in walk where !stop() {
            guard let data = LocalHistory.read(file,limit:131072), let row = (try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
                  let id = row["cliSessionId"] as? String, let title = row["title"] as? String, !title.isEmpty else { continue }
            result[id] = title
        }
        return result
    }
}
public struct CursorRecords: ChatRecords {
    public let name = "Cursor"
    let folder: URL
    public init(home: URL) { folder = home.appendingPathComponent(".cursor/projects") }
    public var isPresent: Bool { FileManager.default.fileExists(atPath:folder.path) }
    public func traces(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:[Trace]] {
        guard let first = subjects.map(\.born).min() else { return [:] }
        let sessions = Transcripts.files(folder,since:first.addingTimeInterval(-86_400),stop:stop,cursor:true)
            .map { Transcripts.Session(id:$0.deletingPathExtension().lastPathComponent,file:$0,owner:nil) }
        return Transcripts(source:name,title:{ _ in nil }).traces(sessions,subjects,stop:stop)
    }
}

// MARK: - OpenCode

public struct OpenCodeRecords: ChatRecords {
    public let name = "OpenCode"
    let file: URL
    public init(home: URL) { file = home.appendingPathComponent(".local/share/opencode/opencode.db") }
    init(base:URL) { file = base.appendingPathComponent("opencode.db") }
    public var isPresent: Bool { FileManager.default.fileExists(atPath:file.path) }
    public func traces(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:[Trace]] {
        guard let db = ReadOnlyDatabase(file) else { return [:] }
        var result = [String:[Trace]]()
        for subject in subjects where !stop() {
            let tail = " from part p join session s on s.id=p.session_id where instr(p.data,?1) and length(p.data)<=1048576 order by p.time_created limit 300"
            let rows = db.rows("select p.session_id,s.title,p.time_created,p.data,s.directory" + tail,[subject.name])
                ?? db.rows("select p.session_id,s.title,p.time_created,p.data,''" + tail,[subject.name]) ?? []
            for (session,parts) in Dictionary(grouping:rows,by:{ $0[0] }) {
                var best: (Background.Evidence,Int,Date?)?
                for row in parts {
                    let body = object(row[3]), when = date(ms:row[2])
                    guard body["type"] as? String == "tool", let state = body["state"] as? [String:Any],state["status"] as? String != "error",let input = state["input"] as? [String:Any] else { continue }
                    let tool = body["tool"] as? String ?? ""
                    let path = ["write","edit"].contains(tool) ? input["filePath"] as? String : nil
                    guard let v = Trace.judge(subject,writes:path.flatMap { AssistantIndex.resolve($0,cwd:row[4]) },adds:tool == "write",command:tool == "bash" ? input["command"] as? String : nil,at:when),
                          v.1 > best?.1 ?? 0 else { continue }
                    best = (v.0,v.1,when)
                }
                guard let best else { continue }
                let time = Int64((best.2 ?? .distantPast).timeIntervalSince1970*1000)
                let asks = db.rows("select p.data from part p join message m on m.id=p.message_id where p.session_id=?1 and p.time_created<=?2 and json_extract(m.data,'$.role')='user' and json_extract(p.data,'$.type')='text' order by p.time_created desc limit 8",[session,time]) ?? []
                let replies = parts.filter { Int64($0[2]) ?? 0 >= time }.map { object($0[3]) }.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
                result[subject.path,default:[]].append(Trace(past:Background(source:name,thread:session,title:parts[0][1],ask:Excerpt.ask(asks.map { object($0[0])["text"] as? String ?? "" },about:subject.name),
                    told:Excerpt.told(replies,about:subject.name),date:best.2,evidence:best.0),score:best.1))
            }
        }
        return result
    }
}
