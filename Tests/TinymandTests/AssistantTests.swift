import XCTest
import SwiftUI
import HubCore
@testable import TapRow

@MainActor final class AssistantTests:XCTestCase {
    let fm=FileManager.default
    var root:URL!
    let client=AssistantClient(provider:"Codex",executable:URL(fileURLWithPath:"/fake/codex"),inode:1,modified:.distantPast)
    override func setUp() async throws {
        _=NSApplication.shared
        root=fm.temporaryDirectory.appendingPathComponent("AI-test-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDown() async throws {try fm.removeItem(at:root)}
    func store()->Store {
        let s=Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false,tracer:Tracer(records:[]),watchHome:root.path)
        s.data.monitor=false;s.data.watchHomeFolder=false
        s.maker.goal="Count example notes";s.maker.input="Three texts";s.maker.output="Total"
        return s
    }
    func chat(_ s:Store)throws ->AssistantDraft {
        try AssistantDraft(s.maker,client:client,language:"en")
    }
    let q=Data(#"{"question":"Count words or lines?","prompt":""}"#.utf8)
    let brief=Data(#"{"question":"","prompt":"Count lines in demo files."}"#.utf8)
    let tool=Data(##"{"script":"#!/bin/sh\n# Title: Count lines\nprintf 'Test only'\n# TINYMAND_RESULT_DIR TINYMAND_RESULT_FILE\n","guide":"Check the count.","samples":[{"name":"notes.txt","content":"hello"}]}"##.utf8)
    func submit(_ s:Store,_ bytes:Data)async throws {
        let shown=try XCTUnwrap(s.maker.interview)
        s.sendAssistant(shown) { _,r in
            XCTAssertEqual(r,shown.request)
            return bytes
        }
        await s.assistantTask?.value
    }

    func testLocalPreviewNoLaunchAndManualAlternative()throws {
        let s=store()
        s.maker.name="not public";s.maker.example="unused"
        s.maker.interview=try chat(s)
        let r=try XCTUnwrap(s.maker.interview?.request)
        XCTAssertTrue(r.text.contains("Three texts"))
        XCTAssertFalse(r.text.contains("unused"))
        XCTAssertFalse(r.text.contains(root.path))
        XCTAssertFalse(fm.fileExists(atPath:s.library.catalog.path))
        XCTAssertNil(s.assistantTask)
        XCTAssertTrue(try s.maker.generate().contains("Tool.sh"))
        let missing=try AssistantDraft(s.maker,client:nil,language:"en")
        XCTAssertThrowsError(try missing.validateSend())
        XCTAssertNil(AssistantClient.find("unrecognized"))
    }
    func testClarificationEditablePromptSeparateImportAndNoApproval()async throws {
        let s=store();s.maker.interview=try chat(s)
        try await submit(s,q)
        XCTAssertEqual(s.maker.interview?.question,"Count words or lines?")
        XCTAssertThrowsError(try s.maker.interview?.validateSend())
        s.maker.interview?.answer="Lines please"
        XCTAssertTrue(try XCTUnwrap(s.maker.interview).request.text.contains("Lines please"))
        try await submit(s,brief)
        XCTAssertTrue(try XCTUnwrap(s.maker.interview).making)
        XCTAssertTrue(s.data.items.isEmpty)
        s.maker.interview?.brief="Count three lines"
        let final=try XCTUnwrap(s.maker.interview).request
        XCTAssertTrue(final.text.contains("Count three lines"))
        XCTAssertFalse(final.text.contains("Lines please"))
        try await submit(s,tool)
        let item=try XCTUnwrap(s.building,s.maker.message)
        XCTAssertTrue(item.approved.isEmpty)
        XCTAssertTrue(s.data.history.isEmpty)
        XCTAssertTrue(s.data.items.count==1 && s.maker.step == .test)
        XCTAssertTrue(item.reportsResult==true)
        XCTAssertTrue(try Script.read(item.path).executable)
        let file=URL(fileURLWithPath:item.path).deletingLastPathComponent().appendingPathComponent("Input/notes.txt")
        XCTAssertEqual(try String(contentsOf:file,encoding:.utf8),"hello")
        XCTAssertTrue(try s.library.load().items[0].approved.isEmpty)
        XCTAssertThrowsError(try s.makePreview())
        XCTAssertNil(s.maker.interview)
    }
    func testCancelAndRepeatedClicksIgnoreLateResults() async throws {
        let s=store()
        var draft=try chat(s);try draft.receive(brief)
        s.maker.interview=draft
        let late=tool
        s.sendAssistant(draft){ _,_ in try? await Task.sleep(nanoseconds:100_000_000);return late }
        let job=try XCTUnwrap(s.assistantTask)
        s.sendAssistant(draft){ _,_ in XCTFail("Duplicate send");return late }
        await Task.yield()
        s.cancelAssistant()
        await job.value
        XCTAssertTrue(s.data.items.isEmpty)
        XCTAssertNil(s.maker.requestID)
        XCTAssertFalse(fm.fileExists(atPath:s.library.catalog.path))
        XCTAssertEqual(s.maker.interview,draft)
    }
    func testStaleConsentCannotSendOrChangeWorkspace()async throws {
        let s=store();var draft=try chat(s);try draft.receive(brief)
        s.maker.interview=draft;s.maker.interview?.brief="Changed"
        s.sendAssistant(draft){ _,_ in XCTFail("Stale draft");return Data() }
        XCTAssertNil(s.assistantTask)
        s.maker.interview=draft
        let packet=tool
        s.sendAssistant(draft){_,_ in packet}
        s.data.activeSpace=UUID()
        await s.assistantTask?.value
        XCTAssertTrue(s.data.items.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath:s.library.catalog.path))
    }
    func testIncompleteReplyAndFailurePreserveEdits()async throws {
        let s=store();s.maker.interview=try chat(s)
        try await submit(s,Data(#"{"question":"why","prompt":"already"}"#.utf8))
        XCTAssertFalse(s.maker.message.isEmpty)
        XCTAssertEqual(s.maker.interview,try chat(s))
        let shown=try XCTUnwrap(s.maker.interview)
        s.sendAssistant(shown){_,_ in throw CocoaError(.fileReadNoSuchFile)}
        await s.assistantTask?.value
        XCTAssertEqual(s.maker.interview,shown)
        XCTAssertNil(s.maker.requestID)
        XCTAssertFalse(s.maker.message.contains("NSCocoa"))
        XCTAssertFalse(fm.fileExists(atPath:s.library.catalog.path))
    }
    func testSensitiveInputAndRoundLimit()throws {
        let s=store()
        s.maker.goal="password=fictional-private-text"
        XCTAssertThrowsError(try chat(s).validateSend())
        s.maker.goal="Help"
        var d=try chat(s)
        for i in 1...3 {try d.receive(q);d.answer="Sample \(i)"}
        XCTAssertTrue(d.request.text.contains("No more questions"))
        XCTAssertThrowsError(try d.receive(q))
        try d.receive(brief)
        d.brief=""
        XCTAssertThrowsError(try d.validateSend())
    }
    func testNoFileEscapesAndAtomicDropOnFailure()throws {
        let valid=try AssistantRequest.decode(AssistantTool.self,from:tool)
        for name in ["../oops.txt","/tmp/demo.txt","x.sh","x.command","a/../b.csv","x.csv\n", "x\u{202e}.txt","h.a.txt"] {
            let bad=AssistantTool(script:valid.script,guide:valid.guide,samples:[.init(name:name,content:"")])
            XCTAssertThrowsError(try bad.save(in:root){_ in XCTFail()})
        }
        let duplicate=AssistantTool(script:valid.script,guide:valid.guide,samples:valid.samples+[.init(name:"NOTES.txt",content:"no")])
        XCTAssertThrowsError(try duplicate.validate())
        XCTAssertThrowsError(try AssistantTool(script:"text",guide:"ok",samples:[]).validate())
        XCTAssertThrowsError(try valid.save(in:root){ _ in throw CocoaError(.fileWriteNoPermission) })
        let created=root.appendingPathComponent("CreatedTools")
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:created.path).isEmpty)
        let other=root.appendingPathComponent("Elsewhere")
        try fm.createDirectory(at:other,withIntermediateDirectories:false)
        try fm.removeItem(at:created);try fm.createSymbolicLink(at:created,withDestinationURL:other)
        XCTAssertThrowsError(try valid.save(in:root){_ in XCTFail()})
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:other.path).isEmpty)
    }
    func testToolFreeArgumentsAndEnvelopes()throws {
        let claude=AssistantClient(provider:"Claude",executable:client.executable,inode:1,modified:.distantPast)
        let args=client.arguments(schema:root)
        XCTAssertTrue(args.contains("read-only") && args.contains("--ephemeral") && args.contains("--ignore-user-config"))
        XCTAssertEqual(args.last,"-")
        XCTAssertTrue(args.contains("features.shell_tool=false"))
        let a=claude.arguments(schema:root)
        XCTAssertEqual(a[(try XCTUnwrap(a.firstIndex(of:"--tools")))+1],"")
        XCTAssertTrue(a.contains("--no-session-persistence") && a.contains("--strict-mcp-config"))
        XCTAssertEqual(try claude.unwrap(Data(#"{"type":"result","is_error":false,"result":"ok"}"#.utf8)),Data("ok".utf8))
        XCTAssertThrowsError(try claude.unwrap(Data(#"{"type":"result","is_error":true,"result":"private"}"#.utf8)))
        XCTAssertThrowsError(try AssistantRequest.decode(AssistantTool.self,from:Data(count:196609)))
        let s=store();var d=try chat(s)
        for r in [d.request.schema,AssistantRequest(making:true,text:"").schema] {
            XCTAssertNotNil(try JSONSerialization.jsonObject(with:Data(r.utf8)))
        }
        try d.receive(q);d.answer="one"
        XCTAssertFalse(a.contains(d.transcript))
    }
    func testSubprocessUsesStdinPrivateDirectoryAndDeletesTemporaryFiles()async throws {
        let program=root.appendingPathComponent("Assistant Fixture")
        // Local simulator only. It cannot contact a provider and does not execute the reply.
        let source="""
        #!/bin/sh
        set -eu
        test -z "${GITHUB_TOKEN:-}" && test -z "${OPENAI_API_KEY:-}" || exit 4
        case "$PWD" in */TinymandAI-*) ;; *) exit 5 ;; esac
        case "$*" in *never-on-command-line*) exit 6 ;; esac
        IFS= read -r first
        test "$first" = "never-on-command-line" || exit 7
        if [ "$1" = "exec" ]; then
          test -f reply.json || exit 8
          printf '%s' "$PWD"
        else
          test "$1" = "-p" || exit 9
          printf '{"type":"result","is_error":false,"result":"%s"}' "$PWD"
        fi
        """
        try Data(source.utf8).write(to:program)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:program.path)
        for provider in ["Claude","Codex"] {
            let executable=try XCTUnwrap(AssistantClient.locate(provider,paths:[program.path]))
            let r=AssistantRequest(making:false,text:"never-on-command-line\n")
            let bytes=try await Task.detached {try AssistantJob().run(executable,r)}.value
            let directory=String(decoding:bytes,as:UTF8.self)
            XCTAssertTrue(directory.contains("TinymandAI-"))
            XCTAssertFalse(fm.fileExists(atPath:directory))
            let job=AssistantJob();job.stop()
            XCTAssertThrowsError(try job.run(executable,r))
        }
    }
}
