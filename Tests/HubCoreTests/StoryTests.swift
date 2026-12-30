import XCTest
import SQLite3
@testable import HubCore

/// Synthetic assistant records in a temporary home. Real conversations are never opened.
final class StoryTests: XCTestCase {
    private var home: URL!
    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("TinymandStory-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:home) }

    private func put(_ path: String, _ text: String) throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(text.utf8).write(to:url); return url
    }
    private func script(_ path: String, _ body: String = "echo hi") throws -> String { try put(path,"#!/bin/bash\n" + body + "\n").path }
    private func json(_ value: Any) -> String { String(decoding:try! JSONSerialization.data(withJSONObject:value,options:[.withoutEscapingSlashes]),as:UTF8.self) }
    private func ms(_ offset: TimeInterval = 0) -> Int64 { Int64((Date().timeIntervalSince1970 + offset)*1000) }
    private func stamp(_ offset: TimeInterval = 0) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return f.string(from:Date().addingTimeInterval(offset))
    }
    private func database(_ path: String, _ statements: [(String,[Any])]) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path,&db),SQLITE_OK); defer { sqlite3_close(db) }
        for (sql,values) in statements {
            var s: OpaquePointer?
            XCTAssertEqual(sqlite3_prepare_v2(db,sql,-1,&s,nil),SQLITE_OK,String(cString:sqlite3_errmsg(db)))
            for (i,v) in values.enumerated() {
                if let n = v as? Int64 { sqlite3_bind_int64(s,Int32(i+1),n) }
                else { sqlite3_bind_text(s,Int32(i+1),"\(v)",-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }
            }
            XCTAssertEqual(sqlite3_step(s),SQLITE_DONE); sqlite3_finalize(s)
        }
    }
    private struct Item { var thread: String, kind: String, at: TimeInterval, body: [String:Any] }
    private func codex(_ threads: [(id:String,title:String,cwd:String,source:String,from:TimeInterval,to:TimeInterval)], _ items: [Item], history: Bool = true) throws {
        try database(".codex/state_5.sqlite",[("create table threads(id text,name text,title text,cwd text,source text,first_user_message text,created_at integer,updated_at integer)",[])] + threads.map {
            ("insert into threads values(?,?,?,?,?,?,?,?)",[$0.id,$0.title,"raw",$0.cwd,$0.source,"最开始的要求是做一个小工具",ms($0.from)/1000,ms($0.to)/1000])
        })
        guard history else { return }
        try database(".codex/thread_history_1.sqlite",[("create table thread_items(thread_id text,turn_id text,rollout_ordinal integer,created_at_ms integer,item_json text,item_type text)",[])] + items.enumerated().map {
            ("insert into thread_items values(?,'t',?,?,?,?)",[$1.thread,Int64($0),ms($1.at),json($1.body),$1.kind])
        })
    }
    private func user(_ id: String, _ at: TimeInterval, _ text: String) -> Item { Item(thread:id,kind:"userMessage",at:at,body:["content":[["type":"text","text":text]]]) }
    private func write(_ id: String, _ at: TimeInterval, _ path: String, _ kind: String = "add") -> Item {
        Item(thread:id,kind:"fileChange",at:at,body:["changes":[["path":path,"kind":["type":kind],"diff":"+echo"]]])
    }
    private func search(_ path: String, link: Conversation? = nil) throws -> Background {
        try XCTUnwrap(Tracer(home:home).search([try XCTUnwrap(Subject(path,link:link))])[path])
    }
    private let a = "00000000-0000-4000-8000-00000000000a", b = "00000000-0000-4000-8000-00000000000b"

    func testCodexFindsAuthorRequestAndExplanation() throws {
        let path = try script("work/打开周报.command")
        try codex([(a,"周报自动化",home.path + "/work","vscode",-600,600),(b,"别的事",home.path,"vscode",-600,600)],[
            user(a,-60,"周报每次都打不开，能不能双击就看？"), user(a,-20,"继续"), write(a,0,path),
            Item(thread:a,kind:"agentMessage",at:5,body:["text":"做好了。\n以后双击 [打开周报.command](\(path)) 就能看到本周周报。\n| 打开周报.command | 表格 |"]),
            Item(thread:b,kind:"commandExecution",at:3,body:["command":"ls","aggregatedOutput":"打开周报.command"])
        ])
        let past = try search(path)
        XCTAssertEqual(past.evidence,.created)
        XCTAssertEqual(past.thread,a); XCTAssertEqual(past.title,"周报自动化"); XCTAssertEqual(past.source,"Codex")
        XCTAssertEqual(past.ask,"周报每次都打不开，能不能双击就看？")
        XCTAssertEqual(past.told,"以后双击 打开周报.command 就能看到本周周报。")
    }
    func testHelperWorkPointsToTheConversationTheUserKnows() throws {
        let path = try script("work/run.command")
        try codex([(a,"主对话",home.path,"vscode",-600,600),(b,"helper",home.path,#"{"subagent":{"thread_spawn":{"parent_thread_id":"\#(a)"}}}"#,-60,60)],
                  [user(a,-90,"请做一个一键启动的脚本"),user(b,-30,"internal instructions for the helper"),write(b,0,path)])
        let past = try search(path)
        XCTAssertEqual(past.thread,a); XCTAssertEqual(past.title,"主对话"); XCTAssertEqual(past.ask,"请做一个一键启动的脚本")
    }
    func testLaterCleanupAndSameNamesAreNotCalledTheAuthor() throws {
        let path = try script("work/start.command")
        try FileManager.default.setAttributes([.creationDate:Date().addingTimeInterval(-40*86_400)],ofItemAtPath:path)
        try codex([(a,"整理文件",home.path,"vscode",-600,600)],[Item(thread:a,kind:"commandExecution",at:0,body:["command":"ls -l \(path)"])])
        XCTAssertEqual(try search(path).evidence,.none)
        let fresh = try script("copy/start.command")
        try FileManager.default.removeItem(at:home.appendingPathComponent(".codex"))
        try codex([(a,"模板",home.path + "/other","vscode",-90_000,600)],[write(a,-3600,home.path + "/other/start.command")])
        XCTAssertEqual(try search(fresh).evidence,.none)
    }
    func testWorkingDirectoryAloneCannotIdentifyAConversation() throws {
        let path = try script("proj/tool.command")
        try codex([(a,"项目",home.path + "/proj","vscode",-600,600)],[],history:false)
        XCTAssertEqual(try search(path).evidence,.none)
        try FileManager.default.removeItem(at:home.appendingPathComponent(".codex"))
        try codex([(a,"项目",home.path + "/proj","vscode",-600,600),(b,"项目二",home.path + "/proj","vscode",-600,600)],[],history:false)
        XCTAssertEqual(try search(path).evidence,.none)
    }
    func testUnknownDatabaseLayoutIsSkipped() throws {
        let path = try script("x.command")
        try database(".codex/state_9.sqlite",[("create table threads(id text)",[])])
        _ = try put(".local/share/opencode/opencode.db","not a database")
        XCTAssertEqual(try search(path).evidence,.none)
    }
    func testClaudeWriteTitleAndSubagent() throws {
        let path = try script("app/看板.command"), folder = ".claude/projects/demo/"
        let rows: [[String:Any]] = [
            ["type":"user","timestamp":stamp(-50),"message":["role":"user","content":"做一个看板，双击能打开"]],
            ["type":"user","isMeta":true,"timestamp":stamp(-40),"message":["role":"user","content":"meta 看板.command 不是用户说的"]],
            ["type":"assistant","timestamp":stamp(),"message":["role":"assistant","content":[["type":"tool_use","name":"Write","input":["file_path":path,"content":"echo"]]]]],
            ["type":"user","timestamp":stamp(1),"message":["role":"user","content":[["type":"tool_result","content":"看板.command written"]]]],
            ["type":"assistant","timestamp":stamp(2),"message":["role":"assistant","content":[["type":"text","text":"双击 `看板.command` 会打开项目看板。"]]]],
            ["type":"custom-title","customTitle":"项目看板","sessionId":a]
        ]
        _ = try put(folder + a + ".jsonl",rows.map(json).joined(separator:"\n"))
        var past = try search(path)
        XCTAssertEqual(past.evidence,.created); XCTAssertEqual(past.title,"项目看板"); XCTAssertEqual(past.ask,"做一个看板，双击能打开")
        XCTAssertEqual(past.told,"双击 看板.command 会打开项目看板。"); XCTAssertEqual(past.source,"Claude")
        // The desktop app's title wins, and a helper's file still belongs to the main conversation.
        _ = try put("Library/Application Support/Claude/claude-code-sessions/x/s.json",json(["cliSessionId":a,"title":"看板二期"]))
        let other = try script("app/同步.command")
        _ = try put(folder + a + "/subagents/agent-1.jsonl",json(["type":"assistant","timestamp":stamp(),"message":["role":"assistant","content":[["type":"tool_use","name":"Bash","input":["command":"cat > \(other) <<EOF"]]]]]))
        past = try search(other)
        XCTAssertEqual(past.thread,a); XCTAssertEqual(past.title,"看板二期"); XCTAssertEqual(past.evidence,.changed)
    }
    func testCursorAndOpenCode() throws {
        let one = try script("c/one.command"), two = try script("o/two.command")
        _ = try put(".cursor/projects/p/agent-transcripts/\(b)/\(b).jsonl",[
            ["role":"user","message":["content":[["type":"text","text":"Make a launcher for my notes"]]]],
            ["role":"assistant","message":["content":[["type":"tool_use","name":"Write","input":["path":one]]]]]].map(json).joined(separator:"\n"))
        XCTAssertEqual(try search(one).source,"Cursor"); XCTAssertEqual(try search(one).ask,"Make a launcher for my notes")
        try database(".local/share/opencode/opencode.db",[
            ("create table session(id text,title text)",[]),("create table message(id text,data text)",[]),
            ("create table part(session_id text,message_id text,time_created integer,data text)",[]),
            ("insert into session values('ses_1','Local launcher')",[]),("insert into message values('m1',?)",[json(["role":"user"])]),("insert into message values('m2',?)",[json(["role":"assistant"])]),
            ("insert into part values('ses_1','m1',?,?)",[ms(-9000/1000),json(["type":"text","text":"Please add a launch script"])]),
            ("insert into part values('ses_1','m2',?,?)",[ms(),json(["type":"tool","tool":"write","state":["input":["filePath":two]]])])
        ])
        let past = try search(two)
        XCTAssertEqual(past.source,"OpenCode"); XCTAssertEqual(past.title,"Local launcher"); XCTAssertEqual(past.ask,"Please add a launch script"); XCTAssertEqual(past.evidence,.created)
        var t = Tool(path:two); t.learn(past,about:two)
        XCTAssertEqual(t.conversation(two)?.client,Conversation.Client.openCode)
    }
    func testUsersOwnLinkWinsAndRecordsStayUntouched() throws {
        let path = try script("work/mine.command")
        try codex([(a,"真正的作者",home.path,"vscode",-600,600),(b,"用户选的",home.path,"vscode",-9000,-8000)],[write(a,0,path)])
        let file = home.appendingPathComponent(".codex/state_5.sqlite"), before = try Data(contentsOf:file)
        let names = try FileManager.default.contentsOfDirectory(atPath:file.deletingLastPathComponent().path).sorted()
        let past = try search(path,link:Conversation(client:.codex,title:"我起的名字",thread:b))
        XCTAssertEqual(past.thread,b); XCTAssertEqual(past.title,"我起的名字"); XCTAssertEqual(past.evidence,.linked)
        XCTAssertEqual(try Data(contentsOf:file),before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:file.deletingLastPathComponent().path).sorted(),names)
    }
    func testStoppedSearchDoesNotClaimNothingWasFound() throws {
        let subject = try XCTUnwrap(Subject(try script("x.command")))
        XCTAssertTrue(Tracer(home:home).search([subject],stop:{ true }).isEmpty)
    }
    func testExcerptsDropNoiseAndSecrets() {
        XCTAssertEqual(Excerpt.clean("<context a=\"1\">\nhidden\n</context>\n# Files mentioned by the user:\n\n## a.md: /Users/x/a.md\n\n## My request for Codex:\n**帮我** 打开 `/Users/x/work/run.command`"),"帮我 打开 run.command")
        for text in ["密码：hunter2 请记住","api_key=abcd1234efgh5678 use it","token: sk-abcdefghijklmnop1234","用 ghp_abcdefghijklmnop1234 登录"] {
            let s = Excerpt.clean(text) ?? ""
            XCTAssertTrue(s.contains("•••"),s)
            for secret in ["hunter2","abcd1234","sk-abc","ghp_"] { XCTAssertFalse(s.contains(secret),s) }
        }
        XCTAssertNil(Excerpt.clean("[Request interrupted by user]")); XCTAssertNil(Excerpt.clean("<a>x</a>"))
        XCTAssertEqual(Excerpt.clean(String(repeating:"字",count:500))?.count,141)
    }
    func testCluesReadWhatTheScriptDoesWithoutGuessing() {
        func kinds(_ s: String) -> [Clue] { Clue.read(s) }
        XCTAssertEqual(kinds("cd \"$DIR\"\npython3 \"$DIR/app.py\" --port 1\nopen \"http://localhost:8123/?a=1\"\nread -r x"),[Clue(.python,"app.py"),Clue(.page,"localhost:8123"),Clue(.input)])
        XCTAssertEqual(kinds("npm run dev"),[Clue(.node)])
        XCTAssertEqual(kinds("# python3 old.py\necho \"python3 fake.py\"\ncat > x <<'EOF'\npython3 inner.py\nEOF\nopen \"$TARGET\"\nkill $pid"),[])
        XCTAssertEqual(kinds("exec claude"),[Clue(.assistant,"claude")])
    }
    func testPlaceUsesReadmeAndQuarantine() throws {
        let path = try script("proj/tools/run.command"); _ = try put("proj/README.md","# 我的小项目\n\ntext")
        setxattr(path,"com.apple.quarantine","0081;65000000;Safari;",21,0,0)
        let place = Place(path,home:home.path)
        XCTAssertEqual(place.project,"我的小项目"); XCTAssertEqual(place.folder,"tools"); XCTAssertEqual(place.bringer,"Safari")
    }
    func testOldLibraryStillOpensAndStoriesAreNeverShared() throws {
        var tool = Tool(path:"/tmp/demo.command",title:"Demo")
        var c = Catalog(); c.items = [tool]
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(c)) as? [String:Any])
        XCTAssertNil(raw["readChats"])
        raw["readChats"] = true
        var item = (raw["items"] as! [[String:Any]])[0]
        item["background"] = ["/tmp/demo.command":["evidence":"future-kind","title":"T"]]
        raw["items"] = [item]
        let read = try JSONDecoder().decode(Catalog.self,from:JSONSerialization.data(withJSONObject:raw))
        XCTAssertEqual(read.items[0].background?["/tmp/demo.command"]?.evidence,.mentioned)
        tool.favorite = true; tool.learn(Background(source:"Codex",thread:a,title:"秘密标题",ask:"私人要求",told:"私人说明",evidence:.created),about:tool.path)
        XCTAssertTrue(tool.matches("秘密标题")); XCTAssertEqual(tool.conversation(tool.path)?.thread,a)
        c.items = [tool]
        let shared = String(decoding:try JSONEncoder().encode(Layout(c)),as:UTF8.self)
        for word in ["秘密标题","私人要求","私人说明",a] { XCTAssertFalse(shared.contains(word)) }
    }
    func testEveryPhraseIsTranslated() throws {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for code in ["zh-Hans","en"] {
            let table = try JSONDecoder().decode([String:String].self,from:Data(contentsOf:root.appendingPathComponent("Resources/Localization/\(code).json")))
            for kind in Clue.Kind.allCases { XCTAssertNotNil(table[kind.rawValue],kind.rawValue) }
        }
    }
}
