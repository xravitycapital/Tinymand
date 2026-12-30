import XCTest
@testable import HubCore

final class AssistantIndexTests:XCTestCase {
    private var home:URL!
    private let fm = FileManager.default
    override func setUpWithError() throws {
        home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:home,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:home) }
    @discardableResult private func put(_ name:String, _ text:String = "#!/bin/zsh\necho demo") throws -> URL {
        let url = home.appendingPathComponent(name)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(text.utf8).write(to:url)
        return url
    }
    private func line(_ row:[String:Any]) throws -> String {
        String(decoding:try JSONSerialization.data(withJSONObject:row),as:UTF8.self) + "\n"
    }
    func testCommonFoldersAreExistingProjectsAndRespectIsolatedHome() throws {
        let roots = ["Documents/Codex","Documents/Claude Code","Documents/deepseek-harness",".cursor/worktrees",
                     "custom/workspaces","Tools/opencode/worktree","Agents/worktrees"]
        for name in roots { try put(name+"/a.command") }
        try put(".codex/sessions/private.jsonl")
        let p = AssistantProjects(home:home,environment:["DSH_HOME":home.path+"/custom","XDG_DATA_HOME":home.path+"/Tools",
                                                         "CLAUDE_CONFIG_DIR":home.path+"/Agents","CODEX_HOME":"relative"])
        XCTAssertEqual(Set(p.common.map(\.path)),Set(roots.map { home.path+"/"+$0 }))
        XCTAssertEqual(p.codex.path,home.path+"/.codex")
        XCTAssertFalse(p.common.contains { $0.path.contains("sessions") })
    }
    func testCodexArchivedPatchAndIndexSkipWeakReferencesAndFailedEdits() throws {
        let target = try put("one/run.command"), copy = try put("two/run.command")
        let id = UUID().uuidString
        try put(".codex/session_index.jsonl",try line(["id":id,"thread_name":"Daily report"]))
        let header = try line(["type":"session_meta","payload":["id":id,"cwd":home.path+"/one"]])
        let write = try line(["type":"event_msg","payload":["type":"patch_apply_end","success":true,"changes":["run.command":["type":"add"]]]])
        let failed = try line(["type":"event_msg","payload":["type":"patch_apply_end","success":false,"changes":[copy.path:["type":"add"]]]])
        let mention = try line(["type":"response_item","payload":["type":"function_call","name":"exec_command","arguments":["cmd":"ls missing.command"]]])
        try put(".codex/archived_sessions/log.jsonl",header+write+failed+mention)
        let result = Tracer(home:home).search(try [target,copy].map { try XCTUnwrap(Subject($0.path)) })
        XCTAssertEqual(result[target.path]?.title,"Daily report")
        XCTAssertEqual(result[target.path]?.evidence,.created)
        XCTAssertEqual(result[copy.path]?.evidence,Background.Evidence.none)
        let leads = AssistantProjects(home:home).leads()
        XCTAssertEqual(leads.targets,[target.path])
        XCTAssertEqual(leads.projects.map(\.path),[home.path+"/one"])
    }
    func testRelativeClaudeWriteAndManualChoiceWins() throws {
        let file = try put("child/example.command")
        let transcript = try line(["sessionId":"abc","cwd":home.path,"message":["role":"assistant","content":[["type":"tool_use","name":"Write","input":["file_path":"child/example.command"]]]]])
        try put(".claude/projects/p/abc.jsonl",transcript)
        let tracer = Tracer(home:home)
        let found = tracer.search([try XCTUnwrap(Subject(file.path))])
        XCTAssertEqual(found[file.path]?.source,"Claude")
        let mine = Conversation(client:.openCode,title:"Manual",thread:"abc")
        let override = tracer.search([try XCTUnwrap(Subject(file.path,link:mine))])
        XCTAssertEqual(override[file.path]?.source,"OpenCode")
        XCTAssertEqual(override[file.path]?.evidence,.linked)
        XCTAssertEqual(override[file.path]?.title,"Manual")
    }
    func testSensitiveTitlesAreOmittedAndWriteArgumentsCanBeEncoded() throws {
        let url = try put("demo.command")
        let start = try line(["version":4,"cwd":home.path,"id":"dsh_02","title":"token=fixture"])
        let record = try line(["type":"tool/call","data":["name":"write","arguments":try line(["path":"demo.command"])]])
        try put(".dsh/sessions/dsh_02.v4.jsonl",start + record)
        let result = Tracer(home:home).search([try XCTUnwrap(Subject(url.path))])
        XCTAssertEqual(result[url.path]?.thread,"dsh_02")
        XCTAssertEqual(result[url.path]?.title,"")
    }
    func testCursorProjectsAreSuggestionsOnly() throws {
        let url = try put("studio/run.command")
        try put("Library/Application Support/Cursor/User/workspaceStorage/test/workspace.json",try line(["folder":url.deletingLastPathComponent().absoluteString]))
        try put("Library/Application Support/Cursor/User/workspaceStorage/other/workspace.json",try line(["folder":"file://untrusted.example/remote"]))
        let leads = AssistantProjects(home:home).leads()
        XCTAssertEqual(leads.projects.map(\.path),[home.path+"/studio"])
        XCTAssertTrue(leads.targets.isEmpty)
    }
    func testHarnessHandlesTitlesMalformedRowsAndMultipleZstandardFrames() throws {
        let file = try put("example.command")
        let header = try line(["type":"header","data":["id":"ds_01","cwd":home.path]])
        let edit = try line(["type":"tool/call","data":["name":"write_file","arguments":["path":"example.command"]]])
        let title = try line(["type":"session/title","data":["title":"Build the demo"]])
        let source = try put("DS/sessions/log.jsonl","broken\n" + header + edit + title)
        let environment = ["DSH_HOME":home.path+"/DS"]
        let subject = try XCTUnwrap(Subject(file.path))
        func checkMatch() {
            let result = Tracer(home:home,environment:environment).search([subject])
            XCTAssertEqual(result[file.path]?.source,"DeepSeek Harness")
            XCTAssertEqual(result[file.path]?.title,"Build the demo")
            XCTAssertEqual(result[file.path]?.thread,"ds_01")
        }
        checkMatch()
        #if canImport(FrameReader)
        // Uncompressed blocks in two independent single-segment frames.
        func frame(_ text:String) -> Data {
            let input = Data(text.utf8), size = input.count, block = (size << 3) | 1
            return Data([0x28,0xb5,0x2f,0xfd,0x20,UInt8(size),UInt8(block & 255),UInt8(block >> 8),0]) + input
        }
        try fm.removeItem(at:source)
        let archive = source.appendingPathExtension("zstd")
        let compressed = frame(header) + frame(edit+title)
        try compressed.write(to:archive)
        XCTAssertEqual(LocalHistory.read(archive),Data((header+edit+title).utf8))
        XCTAssertNil(LocalHistory.read(archive,limit:5))
        checkMatch()
        try compressed.dropLast().write(to:archive)
        XCTAssertNil(LocalHistory.read(archive))
        #endif
    }
    func testNoSymlinksOrOversizedLinesAndCancellation() throws {
        let raw = try put("private/data.jsonl","ignored")
        let link = try put(".codex/sessions/alias.jsonl")
        try fm.removeItem(at:link); try fm.createSymbolicLink(at:link,withDestinationURL:raw)
        XCTAssertNil(LocalHistory.read(link))
        let file = try put("project/key.command")
        let command = try line(["type":"tool_use","name":"Write","input":["path":file.path,"comment":String(repeating:"x",count:1048576)]])
        try put(".dsh/sessions/test.jsonl",command)
        let roots = AssistantProjects(home:home)
        XCTAssertTrue(roots.leads().targets.isEmpty)
        XCTAssertTrue(roots.leads(stop:{ true }).projects.isEmpty)
    }
    func testTitleIsSafeAndCluesDoNotTrustScripts() throws {
        let file = try put("one/run.command","#!/bin/bash\n# Title: Local Notes\ndsh")
        let bad = try put("two/other.command","#!/bin/bash\n# title: secret-password\necho test")
        let tools = Suggestions.tools([file.path,bad.path])
        let tool = try XCTUnwrap(tools.first(where:{ $0.path == file.path }))
        XCTAssertEqual(tool.title,"Local Notes"); XCTAssertEqual(tool.category,"AI 服务")
        XCTAssertTrue(tool.approved.isEmpty)
        let other = try XCTUnwrap(tools.first(where:{ $0.path == bad.path }))
        XCTAssertEqual(other.title,"other"); XCTAssertTrue(other.note.isEmpty)
    }
}
