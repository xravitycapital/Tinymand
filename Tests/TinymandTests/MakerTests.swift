import SwiftUI
import XCTest
@testable import HubCore
@testable import TapRow

@MainActor final class MakerTests:XCTestCase {
    let fm=FileManager.default
    var root:URL!
    var folder:URL { root.appendingPathComponent("Example project") }
    var file:URL { folder.appendingPathComponent("Tool.sh") }
    var reports:URL { folder.appendingPathComponent("Reports") }
    override func setUp() async throws {
        _=NSApplication.shared
        root=fm.temporaryDirectory.appendingPathComponent("maker-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:reports,withIntermediateDirectories:true)
    }
    override func tearDown() async throws {try fm.removeItem(at:root)}
    func write(_ source:String) throws {
        try Data(("#!/bin/sh\n# Title: Tiny demo\n"+source+"\n").utf8).write(to:file)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
    }
    func store() -> Store {
        Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false,tracer:Tracer(records:[]),watchHome:root.path)
    }
    func imported(_ source:String="echo sample") throws -> Store {
        let s=store()
        s.data.monitor=false;s.data.watchHomeFolder=false;s.data.needsWelcome=true
        try write(source)
        try s.inspectMadeTool(folder)
        try s.importMadeTool()
        return s
    }
    func approve(_ s:Store,_ tool:Tool) throws {
        let script=try Script.read(tool.path)
        XCTAssertEqual(URL(fileURLWithPath:tool.path).resolvingSymlinksInPath().path,file.resolvingSymlinksInPath().path)
        var candidate=tool
        candidate.approved=[script.path:script.digest]
        _ = try Script.verified(candidate)
        XCTAssertTrue(s.approve(tool,[script]))
    }
    func tested(_ body:String="echo example") async throws -> Store {
        let s=try imported(body)
        let t=try XCTUnwrap(s.building)
        try approve(s,t)
        try await run(s)
        s.maker.name="Sort sample notes"
        s.maker.example="Five made-up notes became one index."
        return s
    }
    func run(_ s:Store) async throws {
        let current=try XCTUnwrap(s.building)
        let old=s.lastStart(current.id)?.id
        s.perform(current)
        let limit=Date().addingTimeInterval(12)
        while s.busy(current) && Date()<limit { try await Task.sleep(for:.milliseconds(30)) }
        XCTAssertFalse(s.busy(current))
        XCTAssertNotEqual(s.lastStart(current.id)?.id,old)
    }
    func testPromptUsesOnlyTheChosenFieldsAndPlatform() throws {
        var m=MakerDraft()
        XCTAssertThrowsError(try m.generate())
        m.goal="Sort examples";m.input="Pictures";m.output="Copies"
        for assistant in ["Codex","Claude"] {
            m.assistant=assistant
            let p=try m.generate()
            for text in [assistant,"macOS","Tool.sh","Sort examples","Pictures","Copies","TINYMAND_RESULT_DIR","TINYMAND_RESULT_FILE"] { XCTAssertTrue(p.contains(text),text) }
            XCTAssertFalse(p.contains(root.path))
        }
        let s=store();s.maker=m;s.makeTool();s.sheet=nil;s.makeTool()
        XCTAssertEqual(s.maker.goal,m.goal)
        XCTAssertFalse(fm.fileExists(atPath:s.library.catalog.path))
    }
    func testImportAndApprovalAreSeparateFromRealRun() async throws {
        let s=try imported("echo example > marker")
        let tool=try XCTUnwrap(s.building)
        let output=folder.appendingPathComponent("marker")
        XCTAssertTrue(s.pending(tool)); XCTAssertTrue(s.data.history.isEmpty)
        XCTAssertNil(s.data.needsWelcome); XCTAssertFalse(s.data.monitor)
        XCTAssertFalse(fm.fileExists(atPath:output.path))
        try approve(s,tool)
        XCTAssertFalse(fm.fileExists(atPath:output.path));XCTAssertTrue(s.data.history.isEmpty)
        XCTAssertThrowsError(try s.makePreview())
        try await run(s)
        XCTAssertTrue(fm.fileExists(atPath:output.path))
        let next=store()
        XCTAssertEqual(next.data.pinned.first?.id,tool.id)
        XCTAssertNotNil(next.data.items[0].testedRun(in:next.data))
    }
    func testAmbiguousLinksOrChangedPreviewCannotImport() throws {
        let s=store()
        try write("echo ok")
        try s.inspectMadeTool(folder)
        try write("echo updated")
        XCTAssertThrowsError(try s.importMadeTool())
        let link=folder.appendingPathComponent("Alias.sh")
        try fm.createSymbolicLink(at:link,withDestinationURL:file)
        XCTAssertThrowsError(try s.inspectMadeTool(folder))
        XCTAssertThrowsError(try s.inspectMadeTool(link))
        XCTAssertTrue(s.data.items.isEmpty)
        XCTAssertThrowsError(try s.inspectMadeTool(URL(string:"https://example.org/tool.sh")!))
    }
    func testDuplicateReusesIDAndDoesNotOverwrite() throws {
        let s=try imported()
        let id=s.data.items[0].id
        s.data.items[0].title="Personal name"
        try s.inspectMadeTool(file);XCTAssertEqual(s.maker.candidate?.existing,true)
        try s.importMadeTool()
        XCTAssertEqual(s.data.items.count,1);XCTAssertEqual(s.building?.id,id)
        XCTAssertEqual(s.building?.title,"Personal name")
    }
    func testRunEvidenceRequiresCurrentScriptAndConfiguration() async throws {
        let s=try await tested()
        let t=try XCTUnwrap(s.building), r=try XCTUnwrap(s.lastStart(t.id))
        XCTAssertEqual(r.testStamp,t.makerStamp)
        XCTAssertNoThrow(try s.makePreview())
        var changed=t;changed.mode = .terminal
        XCTAssertNil(changed.testedRun(in:s.data))
        try write("echo different")
        XCTAssertThrowsError(try s.makePreview())
        try approve(s,t)
        XCTAssertThrowsError(try s.makePreview())
        try await run(s);XCTAssertNoThrow(try s.makePreview())
        s.data.history=[]
        XCTAssertThrowsError(try s.makePreview())
    }
    func testFailedCancelledBusyAndLegacyRunsCannotShare() async throws {
        let s=try await tested("exit 1")
        let t=try XCTUnwrap(s.building)
        XCTAssertThrowsError(try s.makePreview())
        s.data.record(.init(tool:t,action:.start,result:"执行成功"))
        XCTAssertThrowsError(try s.makePreview())
        s.log(.init(tool:t,action:.start,result:"已取消"))
        XCTAssertThrowsError(try s.makePreview())
        let live=try await tested()
        let id=try XCTUnwrap(live.building?.id)
        live.processes[id]=Process()
        XCTAssertThrowsError(try live.makePreview())
        live.processes[id]=nil
    }
    func testReportsAndStaleFilesGuardSharing() async throws {
        let s=try await tested(#"""
        if ! test -f "$TINYMAND_RESULT_DIR/index.txt"; then
          echo sample > "$TINYMAND_RESULT_DIR/index.txt"
        fi
        echo index.txt > "$TINYMAND_RESULT_FILE"
        """#)
        let t=try XCTUnwrap(s.building)
        XCTAssertEqual(t.resultLocation?.path,reports.standardizedFileURL.path);XCTAssertEqual(t.reportsResult,true)
        XCTAssertNoThrow(try s.makePreview())
        try await run(s)
        XCTAssertEqual(s.lastStart(t.id)?.runFile?.state,.unchanged)
        XCTAssertNoThrow(try s.makePreview())
        try Data("overwritten by another tool".utf8).write(to:reports.appendingPathComponent("index.txt"))
        XCTAssertThrowsError(try s.makePreview())
        let missing=try await tested("# TINYMAND_RESULT_DIR TINYMAND_RESULT_FILE\nexit 0")
        XCTAssertThrowsError(try missing.makePreview())
    }
    func testDefaultPostIsIndependentAndCodeIsExplicit() async throws {
        let s=try await tested("echo PrivateLog")
        s.maker.prompt="Private prompt";s.maker.goal="Private goal"
        s.data.items[0].note="Private note"
        let post=try s.makePreview()
        for word in ["Private",file.path,"Tool.sh","Tiny demo",post.runID.uuidString] {
            XCTAssertFalse(post.body.contains(word))
        }
        s.maker.includeCode=true
        let script=try s.makePreview()
        XCTAssertTrue(script.body.contains("echo PrivateLog"))
        XCTAssertFalse(script.browserURL.absoluteString.contains("PrivateLog"))
        XCTAssertFalse(script.browserURL.absoluteString.contains("body="))
        XCTAssertEqual(URLComponents(url:post.browserURL,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="body"})?.value,post.body)
        s.maker.includeCode=false;s.maker.example=String(repeating:"图",count:350)
        let long=try s.makePreview()
        XCTAssertFalse(long.browserURL.absoluteString.contains("body="))
        XCTAssertEqual(script.browserURL.host,"github.com")
        XCTAssertEqual(script.browserURL.path,"/xravitycapital/Tinymand/discussions/new")
    }
    func testSensitiveFieldsAndMarkdownCannotLeak() async throws {
        let s=try await tested("token=not-a-real-secret\necho ok")
        XCTAssertNoThrow(try s.makePreview())
        s.maker.includeCode=true; XCTAssertThrowsError(try s.makePreview())
        s.maker.includeCode=false
        for bad in ["~/private", "/Users/demo/file", #"D:\secret\foo"#, "person@example.com","@somebody","password=example",
                    "https://example.org/secret","abc\u{202e}def","<img>","token: fake","12345678901"] {
            s.maker.example=bad
            XCTAssertThrowsError(try s.makePreview(),bad)
        }
    }
    private let viewer=Data(#"{"data":{"viewer":{"login":"test-account"}}}"#.utf8)
    private let reply=Data(#"{"data":{"createDiscussion":{"discussion":{"url":"https://github.com/xravitycapital/Tinymand/discussions/33"}}}}"#.utf8)
    func testPublishChecksAccountPreviewAndDestinationOnce() async throws {
        let s=try await tested()
        let post=try s.makePreview()
        s.maker.preview=post;s.maker.account="test-account"
        var requests=[Data]()
        func transport(_ request:Data) async throws ->Data {
            requests.append(request)
            return requests.count==1 ? viewer : reply
        }
        let url=try await s.publishMaker(post,transport:transport)
        XCTAssertEqual(url.lastPathComponent,"33")
        let body=try XCTUnwrap(try JSONSerialization.jsonObject(with:requests[1]) as? [String:Any])
        let params=try XCTUnwrap(body["variables"] as? [String:[String:String]])["input"]
        XCTAssertEqual(params?["title"],post.title);XCTAssertEqual(params?["body"],post.body)
        XCTAssertEqual(params?["categoryId"],Community.category)
        XCTAssertEqual(params?["repositoryId"],Community.repo)
        do { _=try await s.publishMaker(post,transport:transport);XCTFail("duplicate") } catch {}
        XCTAssertEqual(requests.count,2)
    }
    func testNoMutationForChangedAccountOrPostAndNoRetryOnUncertainResult() async throws {
        let s=try await tested()
        let post=try s.makePreview()
        s.maker.preview=post;s.maker.account="wrong-user"
        var mutations=0
        func offline(_ request:Data) async throws ->Data {
            if String(decoding:request,as:UTF8.self).contains("mutation") { mutations+=1; return Data("{}".utf8) }
            return viewer
        }
        do { _=try await s.publishMaker(post,transport:offline);XCTFail() } catch {}
        s.maker.account="test-account";s.maker.name="Edited"
        do { _=try await s.publishMaker(post,transport:offline);XCTFail() } catch {}
        XCTAssertEqual(mutations,0)
        s.maker.name="Sort sample notes"
        for _ in 0..<2 {do { _=try await s.publishMaker(post,transport:offline);XCTFail() } catch {}}
        XCTAssertEqual(mutations,1)
        XCTAssertNil(s.community.links[post.runID])
        let bad=String(decoding:reply,as:UTF8.self).replacingOccurrences(of:"github.com",with:"example.org")
        XCTAssertThrowsError(try Community.response(Data(bad.utf8),viewer:false))
    }
}
