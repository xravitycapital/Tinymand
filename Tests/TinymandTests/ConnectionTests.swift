import Foundation
import XCTest
import SwiftUI
import HubCore
@testable import TapRow

@MainActor final class ConnectionTests:XCTestCase {
    private var root:URL!
    private var state:Store!
    override func setUp()async throws {
        _=NSApplication.shared
        root=FileManager.default.temporaryDirectory.appendingPathComponent("Connections-"+UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        state=Store(library:Library(folder:root),refreshEnabled:false,tracer:Tracer(records:[]),watchHome:root.path)
        state.data.monitor=false;state.data.needsWelcome=true
    }
    override func tearDown()async throws {try FileManager.default.removeItem(at:root)}
    func testPresetDestinationsAndCommandsAreDistinct()throws {
        XCTAssertEqual(Set(AIProfile.choices.map(\.id)).count,11)
        for provider in AIProfile.choices {
            var p=provider
            if p.cli {XCTAssertNotNil(p.guide);continue}
            if p.editable {p.base=p.id=="Qwen" ? "https://test.cn-beijing.maas.aliyuncs.com/compatible-mode/v1":"https://example.com/v1"}
            if p.model.isEmpty {p.model="demo/model-1.0:q4"}
            let target=try p.checked()
            XCTAssertEqual(target.id,provider.id)
            let req=try AITransport.make(target,p.needsKey ? "test-key":"",nil)
            XCTAssertEqual(req.httpMethod,"GET")
            XCTAssertNil(req.httpBody)
            XCTAssertEqual(req.url?.absoluteString,target.base+"/models")
            XCTAssertTrue(p.local || req.url?.scheme=="https")
        }
    }
    func testOnlyExplicitLoopbackMayUseHTTPAndRejectAmbiguousURLs()throws {
        for invalid in ["http://example.com/v1","https://name:pw@host","http://localhost.example/v1",
                        "http://127.0.0.1@other","https://host/?key=demo","https://host#path","file:///example",
                        "https://example.com/v1/%2e%2e","https://example.com/../x","https://example.com:89000",
                        "http://localhost\\@other","https://example.com/secret\n/more"] {
            XCTAssertThrowsError(try AIProfile("Custom",invalid,"test").checked(),invalid)
        }
        XCTAssertEqual(try AIProfile("Custom","http://localhost:1234/v1/chat/completions/","m").checked().base,"http://127.0.0.1:1234/v1")
        XCTAssertEqual(try AIProfile("Custom","https://example.com","m").checked().endpoint,"https://example.com/v1/chat/completions")
        XCTAssertThrowsError(try AIProfile("OpenAI","https://example.com/v1","m",.responses).checked())
        XCTAssertThrowsError(try AIProfile("Qwen","https://host.invalid","m").checked())
        XCTAssertThrowsError(try AIProfile("Custom","https://test.invalid","").checked())
    }
    func testKeyStaysOutOfInterviewCatalogBackupAndOtherOrigins()throws {
        let c=state.connections
        let p=AIProfile("Custom","https://example.com/v1","demo")
        let secret="only-for-this-test"
        try c.save(p,input:secret,remember:false)
        let file=root.appendingPathComponent("AIConnections.json")
        XCTAssertFalse(try String(contentsOf:file,encoding:.utf8).contains(secret))
        XCTAssertFalse(FileManager.default.fileExists(atPath:state.library.catalog.path))
        let client=try XCTUnwrap(c.client("Custom"))
        XCTAssertEqual(try c.key(p),secret)
        state.maker.assistant="Custom";state.maker.goal="Count words"
        try state.startInterview()
        XCTAssertFalse(try XCTUnwrap(state.maker.interview).request.text.contains(secret))
        XCTAssertEqual(client.destination,"https://example.com/v1/chat/completions")
        XCTAssertNil(state.assistantTask)
        var different=p;different.base="https://elsewhere.invalid/v1"
        XCTAssertEqual(try c.key(different),"")
        different=p;different.format = .messages
        XCTAssertEqual(try c.key(different),"")
        let reopened=AIConnections(folder:root,system:false)
        XCTAssertEqual(reopened.active,"Custom")
        XCTAssertEqual(try reopened.key(p),"")
        try c.forget("Custom")
        XCTAssertNil(c.active);XCTAssertFalse(c.hasKey(p))
        XCTAssertThrowsError(try c.save(p,input:"x\nheader",remember:false))
        XCTAssertThrowsError(try c.save(AIProfile.preset("OpenAI")!,input:"",remember:false))
    }
    func testProviderSpecificHeadersAndPayloads()throws {
        for p in [AIProfile.preset("OpenAI")!,AIProfile.preset("Claude API")!,AIProfile.preset("Gemini")!] {
            let msg=AssistantRequest(making:true,text:"synthetic input")
            let request=try AITransport.make(p,"test-key",msg)
            let data=try XCTUnwrap(request.httpBody)
            let body=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
            XCTAssertEqual(request.httpMethod,"POST")
            XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("test-key"))
            XCTAssertEqual(request.url?.absoluteString,p.endpoint)
            XCTAssertEqual(body["model"] as? String,p.model)
            if p.format == .messages {
                XCTAssertEqual(request.value(forHTTPHeaderField:"x-api-key"),"test-key")
                XCTAssertNil(request.value(forHTTPHeaderField:"Authorization"))
                XCTAssertEqual(body["max_tokens"] as? Int,8192)
            } else {XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"),"Bearer test-key")}
            if p.format == .responses {
                XCTAssertEqual(body["store"] as? Bool,false)
                XCTAssertEqual(body["input"] as? String,msg.text)
            } else {XCTAssertNotNil(body["messages"])}
        }
    }
    func testDecodesOnlyFinalTextAndRejectsTruncatedOutput()throws {
        for (kind,raw) in [(AIProfile.Format.messages,#"{"content":[{"type":"thinking","text":"ignore"},{"type":"text","text":"answer"}]}"#),
           (.chat,#"{"choices":[{"message":{"content":"answer"}}]}"#),
           (.responses,#"{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"answer"}]}]}"#)] {
            XCTAssertEqual(try AITransport.output(Data(raw.utf8),kind),Data("answer".utf8))
        }
        let raw=Data(#"{"data":[{"id":"ok"},{"id":"ok"},{"id":"bad\nvalue"}]}"#.utf8)
        XCTAssertEqual(try AITransport.models(raw),["ok"])
        for code in [301,307,401,403,429,500] {XCTAssertThrowsError(try AITransport.check(code))}
        XCTAssertThrowsError(try AITransport.output(Data(#"{"choices":[{"finish_reason":"length","message":{"content":"x"}}]}"#.utf8),.chat))
        XCTAssertThrowsError(try AITransport.output(Data(#"{"error":{"message":"Private server text"}}"#.utf8),.messages))
    }
    func testFirstToolFromWelcomeToResultAndReuse()async throws {
        let s=try XCTUnwrap(state)
        try s.tryFirstTool()
        let t=try XCTUnwrap(s.building)
        XCTAssertTrue(t.approved.isEmpty && s.data.history.isEmpty)
        XCTAssertTrue(s.data.isPinned(t));XCTAssertNil(s.data.needsWelcome)
        try s.tryFirstTool()
        XCTAssertEqual(s.data.items.count,1)
        XCTAssertTrue(s.approve(t,[try Script.read(t.path)]))
        XCTAssertTrue(s.data.history.isEmpty)
        let ready=try XCTUnwrap(s.building)
        s.perform(ready)
        let end=Date().addingTimeInterval(15)
        while s.busy(ready) && Date()<end {try await Task.sleep(for:.milliseconds(30))}
        let r=try XCTUnwrap(ready.testedRun(in:s.data))
        let result=try XCTUnwrap(r.outputState(for:ready).file)
        XCTAssertEqual(try String(contentsOf:URL(fileURLWithPath:result.path),encoding:.utf8),"3\n")
        XCTAssertTrue(s.maker.name.isEmpty && s.maker.example.isEmpty)
    }
    func testAutoNameIndependentOfOtherSpaces()throws {
        let name=state.suggestedSpaceName
        try state.data.updateSpace(id:nil,name:name,members:[])
        XCTAssertNotEqual(state.suggestedSpaceName,name)
        XCTAssertNil(state.data.workspaceNameError(state.suggestedSpaceName))
    }
    func testLoopbackModelsAndReviewWithExplicitSends()async throws {
        // The fixture is supplied only by the local integration runner, never discover a service.
        guard let raw=ProcessInfo.processInfo.environment["TINYMAND_FIXTURE_PORT"],let port=UInt16(raw),port>1024 else {
            throw XCTSkip("Start the isolated provider fixture to check the HTTP boundary.")
        }
        let s=try XCTUnwrap(state)
        let base="http://127.0.0.1:\(port)/v1"
        let p=AIProfile("Custom",base,"fixture")
        let list=try AITransport.make(p,"",nil)
        let values=try await AITransport().fetch(list)
        XCTAssertEqual(try AITransport.models(values),["fixture"])
        try s.connections.save(p,input:"",remember:false)
        s.maker.assistant=p.id;s.maker.goal="Count files"
        try s.startInterview()
        for step in 0...2 {
            let draft=try XCTUnwrap(s.maker.interview)
            s.sendAssistant(draft)
            await s.assistantTask?.value
            if step==0 {
                XCTAssertEqual(s.maker.interview?.question,"Which files?")
                XCTAssertEqual(s.maker.interview?.choices,["Examples only","drafts"])
                s.maker.interview?.answer="Examples only"
            }
            if step==1 {XCTAssertEqual(s.maker.interview?.brief,"Count the example files.")}
        }
        let t=try XCTUnwrap(s.building,s.maker.message)
        XCTAssertTrue(t.approved.isEmpty && s.data.history.isEmpty)
        var bad=p;bad.base=base+"/redirect"
        do {
            _=try await AITransport().fetch(AITransport.make(bad,"test-placeholder",nil));XCTFail("Redirect followed")
        }catch {XCTAssertFalse(error.localizedDescription.contains("test-placeholder"))}
    }
}
