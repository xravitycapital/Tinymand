import Foundation

/// A temporary, path-keyed index. No script bodies, commands or transcripts are retained.
final class AssistantIndex {
    typealias Row = [String:Any]
    let roots: AssistantProjects
    let stop: @Sendable () -> Bool
    let wanted: Set<String>?
    var projects = [String:String]()
    var matches = [String:Trace]()
    var partial = false
    private var titles = [String:String]()
    private var client = "", thread = "", cwd = "", title = ""
    private var date: Date?
    private let stamp = ISO8601DateFormatter()
    init(_ roots: AssistantProjects, wanted:Set<String>? = nil, stop:@escaping @Sendable () -> Bool) {
        self.roots = roots; self.stop = stop; self.wanted = wanted
        stamp.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    }

    private func start(_ source:String, _ id:String) {
        client = source; thread = validID(id); cwd = ""; title = ""; date = nil
    }
    private func validID(_ id:String) -> String {
        guard (1...128).contains(id.utf8.count), id.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }) else { return "" }
        return id
    }
    private func remember(_ dir:String) {
        guard AssistantProjects.local(dir) else { return }
        cwd = URL(fileURLWithPath:dir).standardizedFileURL.path
        if projects.count < 1500 { projects[cwd] = client } else { partial = true }
    }
    private func name(_ text:String) {
        guard !thread.isEmpty, !text.isEmpty, !Excerpt.containsSensitive(String(text.prefix(512))),
              let safe = Excerpt.clean(String(text.prefix(512)),limit:80) else { return }
        title = safe
        if titles.count < 10000 { titles[client + "/" + thread] = safe }
    }
    private func hit(_ file:String, rank:Int) {
        guard !thread.isEmpty, file.utf8.count < 4096,
              Script.extensions.contains((file as NSString).pathExtension.lowercased()) else { return }
        guard let path = Self.resolve(file,cwd:cwd), wanted?.contains(path) != false else { return }
        guard matches.count < 20000 else { partial = true; return }
        if let prior = matches[path], prior.score >= rank { return }
        let evidence:Background.Evidence = rank >= 90 ? .created : rank >= 60 ? .changed : .mentioned
        matches[path] = Trace(past:Background(source:client,thread:thread,title:title,date:date,evidence:evidence),score:rank)
        if rank >= 60 && projects.count < 1500 { projects[(path as NSString).deletingLastPathComponent] = client }
    }
    static func resolve(_ file:String, cwd:String) -> String? {
        guard !file.isEmpty, file.hasPrefix("/") || AssistantProjects.local(cwd) else { return nil }
        let full = file.hasPrefix("/") ? file : cwd + "/" + file
        guard AssistantProjects.local(full) else { return nil }
        let path = URL(fileURLWithPath:full).standardizedFileURL.path
        return AssistantProjects.local(path) ? path : nil
    }

    private func string(_ row:Row, _ keys:String...) -> String {
        for key in keys { if let s = row[key] as? String, !s.isEmpty { return s } }
        return ""
    }
    private func json(_ value:Any?) -> Row {
        if let row = value as? Row { return row }
        guard let text = value as? String, text.utf8.count <= LocalHistory.mib,
              let row = try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? Row else { return [:] }
        return row
    }
    private static let references = try! NSRegularExpression(pattern:#"(?:^|[\s"'=><])((?:/|\.{1,2}/)?[^\s"'<>|;=]{1,1024}?\.(?:command|zsh|bash|sh))(?=$|[\s"';<>|])"#,options:.caseInsensitive)
    private func tool(_ key:String, _ raw:Any?) {
        let input = json(raw)
        let path = string(input,"file_path","filePath","path","file","target")
        switch key.lowercased() {
        case "write","write_file","writefile","create_file","createfile": hit(path,rank:92)
        case "edit","edit_file","multiedit","strreplace","replace","replace_in_file": hit(path,rank:65)
        case "apply_patch","patch":
            let patch = raw as? String ?? string(input,"patch","input")
            for line in patch.split(separator:"\n").prefix(4000) {
                for prefix in ["*** Add File: ","*** Update File: "] where line.hasPrefix(prefix) {
                    hit(String(line.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines),rank:prefix.contains("Add") ? 99 : 65)
                }
            }
        case "bash","shell","exec_command","commandexecution","shell_command","run_terminal_cmd":
            let text = String(string(input,"command","cmd","script").prefix(32768))
            let old = cwd
            let dir = string(input,"workdir","cwd")
            if AssistantProjects.local(dir) { cwd = dir }
            defer { cwd = old }
            for match in Self.references.matches(in:text,range:NSRange(text.startIndex...,in:text)).prefix(60) {
                if let range = Range(match.range(at:1),in:text) {
                    let prefix = text[..<range.lowerBound].trimmingCharacters(in:CharacterSet(charactersIn:" \"'\t"))
                    hit(String(text[range]),rank:prefix.hasSuffix(">") && !prefix.hasSuffix("2>") ? 62 : 25)
                }
            }
        default: break
        }
    }
    private func record(_ row:Row, depth:Int = 0) {
        guard depth <= 3 else { return }
        let type = string(row,"type","event")
        let data = json(row["data"]), payload = json(row["payload"])
        let meta = type == "session_meta" ? payload : (["header","session","session_header"].contains(type) && !data.isEmpty ? data : row)
        let id = string(meta,"sessionId","session_id","thread_id")
        if !id.isEmpty { thread = validID(id) }
        else if ["session_meta","header","session","session_header"].contains(type) || meta["version"] is NSNumber {
            let value = string(meta,"id")
            if !value.isEmpty { thread = validID(value) }
        }
        if let time = row["timestamp"] as? String { date = stamp.date(from:time) }
        remember(string(meta,"cwd","directory","workspace"))
        if type == "turn_context" { remember(string(payload,"cwd")) }
        name(string(meta,"customTitle","aiTitle","thread_name","title"))
        switch type {
        case "session/title","session/rename": name(string(data,"title"))
        case "response_item": record(payload,depth:depth+1)
        case "event_msg" where string(payload,"type") == "patch_apply_end" && payload["success"] as? Bool == true:
            for (file,kind) in json(payload["changes"]) {
                let change = string(json(kind),"type")
                if change != "delete" { hit(file,rank:change == "add" ? 100 : 66) }
            }
        case "fileChange":
            for change in row["changes"] as? [Row] ?? [] {
                let kind = string(json(change["kind"]),"type")
                if kind != "delete" { hit(string(change,"path"),rank:kind == "add" ? 99 : 65) }
            }
        case "commandExecution": tool(type,row)
        case "tool/call": tool(string(data,"name","tool"),data["arguments"] ?? data["input"])
        case "tool":
            let state = json(row["state"])
            if string(state,"status") != "error" { tool(string(row,"tool"),state["input"]) }
        case "tool_use","tool_call","function_call","custom_tool_call": tool(string(row,"name","tool"),row["input"] ?? row["arguments"])
        default: break
        }
        let message = row["message"] as? Row ?? row
        if string(message,"role") == "assistant" || string(row,"role","type") == "assistant" {
            for part in message["content"] as? [Row] ?? [] where ["tool_use","tool_call"].contains(string(part,"type")) {
                record(part,depth:depth+1)
            }
        }
    }
    private func lines(_ data:Data, handle:(Row)->Void) {
        var start = data.startIndex
        while start < data.endIndex && !stop() {
            let end = data.lineEnd(from:start)
            defer { start = end + 1 }
            guard end-start <= LocalHistory.mib else { partial = true; continue }
            guard let row = try? JSONSerialization.jsonObject(with:data[start..<end]) as? Row else { continue }
            handle(row)
        }
    }
    func collect() {
        if let data = LocalHistory.read(roots.codex.appendingPathComponent("session_index.jsonl")) {
            lines(data) { start("Codex",string($0,"id")); name(string($0,"thread_name")) }
        }
        let folders = [("Codex",roots.codex,"sessions"),("Codex",roots.codex,"archived_sessions"),
                       ("Claude",roots.claude,"projects"),("DeepSeek Harness",roots.deepSeek,"sessions"),
                       ("Cursor",roots.cursor,"projects"),("OpenCode",roots.openCode,"sessions")]
        for (source,base,part) in folders {
            if stop() { return }
            var left = 96 * LocalHistory.mib
            let files = LocalHistory.recent(base.appendingPathComponent(part),stop:stop) {
                ($0.pathExtension == "jsonl" || $0.lastPathComponent.hasSuffix(".jsonl.zstd")) &&
                (source != "Cursor" || $0.path.contains("/agent-transcripts/")) && !$0.path.contains("/subagents/")
            }
            if files.count == 800 { partial = true }
            for file in files {
                if stop() { return }
                if left <= 0 { partial = true; break }
                guard let data = LocalHistory.read(file,limit:left) else { partial = true; continue }
                left -= data.count
                if data.count == 24*LocalHistory.mib { partial = true }
                start(source,file.lastPathComponent.components(separatedBy:".")[0])
                lines(data) { record($0) }
            }
        }
        if wanted == nil { projectMetadata() }
        for (path,hit) in matches {
            if let name = titles[hit.past.source + "/" + hit.past.thread] { matches[path]?.past.title = name }
        }
    }
    private func projectMetadata() {
        let folder = roots.support.appendingPathComponent("Cursor/User/workspaceStorage")
        for file in LocalHistory.recent(folder,stop:stop,accept:{ $0.lastPathComponent == "workspace.json" }) {
            if stop() { return }
            guard let data = LocalHistory.read(file,limit:64*1024),
                  let row = try? JSONSerialization.jsonObject(with:data) as? Row,
                  let url = URL(string:string(row,"folder")), url.isFileURL, (url.host ?? "").isEmpty else { continue }
            start("Cursor",""); remember(url.path)
        }
        if !stop(), let state = ReadOnlyDatabase.latest("state",in:roots.codex).flatMap(ReadOnlyDatabase.init) {
            var dirs = [String:String]()
            for row in state.rows("SELECT id,cwd FROM threads LIMIT 5000") ?? [] {
                start("Codex",row[0]); remember(row[1]); dirs[row[0]] = row[1]
            }
            if !stop(), let history = ReadOnlyDatabase.latest("thread_history",in:roots.codex).flatMap(ReadOnlyDatabase.init) {
                let sql = "SELECT thread_id,item_type,item_json FROM thread_items WHERE item_type IN ('fileChange','commandExecution') AND length(item_json)<=1048576 AND instr(item_json,'.command')>0 ORDER BY created_at_ms DESC LIMIT 2000"
                for row in history.rows(sql) ?? [] {
                    if stop() { return }
                    start("Codex",row[0]); remember(dirs[row[0]] ?? "")
                    var item = json(row[2]); item["type"] = row[1]; record(item)
                }
            }
        }
        if !stop(), let db = ReadOnlyDatabase(roots.openCode.appendingPathComponent("opencode.db")) {
            let tail = " FROM part p JOIN session s ON p.session_id=s.id WHERE instr(p.data,'.command')>0 AND length(p.data)<=1048576 ORDER BY p.time_created DESC LIMIT 2000"
            let rows = db.rows("SELECT s.id,s.directory,p.data" + tail) ?? db.rows("SELECT s.id,'',p.data" + tail) ?? []
            for row in rows {
                if stop() { return }
                start("OpenCode",row[0]); remember(row[1]); record(json(row[2]))
            }
        }
    }
}

struct LocalSessions:ChatRecords {
    let roots:AssistantProjects
    let name = "DeepSeek Harness"
    var isPresent:Bool {
        [roots.codex,roots.deepSeek,roots.cursor,roots.openCode,roots.claude].contains { AssistantProjects.directory($0.path) }
    }
    func traces(_ subjects:[Subject],stop:@Sendable () -> Bool) -> [String:[Trace]] {
        withoutActuallyEscaping(stop) { cancelled in
            let index = AssistantIndex(roots,wanted:Set(subjects.map(\.path)),stop:cancelled)
            index.collect()
            return index.matches.mapValues { [$0] }
        }
    }
}
