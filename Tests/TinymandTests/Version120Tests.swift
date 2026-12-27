import Darwin
import SwiftUI
import XCTest
@testable import HubCore
@testable import TapRow

@MainActor final class Version120Tests:XCTestCase {
    private var root:URL!
    private let fm = FileManager.default
    override func setUp() async throws {
        _ = NSApplication.shared
        root = fm.temporaryDirectory.appendingPathComponent("workflow-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDown() async throws { try fm.removeItem(at:root) }
    private func script(_ file:String,_ body:String = "echo test") throws -> Tool {
        let f = root.appendingPathComponent(file)
        try Data(("#!/bin/sh\n"+body+"\n").utf8).write(to:f)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:f.path)
        var item = Tool(path:f.path,title:file,category:"Demo")
        item.approved[item.path] = try Script.read(item.path).digest
        return item
    }
    private func store() -> Store {
        Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false,tracer:Tracer(records:[]),watchHome:root.path)
    }
    private func wait(_ timeout:TimeInterval = 10,line:UInt = #line,_ ready:()->Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !ready() && Date()<end { try await Task.sleep(for:.milliseconds(30)) }
        XCTAssertTrue(ready(),line:line)
    }
    func testWelcomeSkipDoesNotWatchOrReappearForExistingLibrary() throws {
        let lib = Library(folder:root.appendingPathComponent("Library"))
        let s = Store(library:lib,tracer:Tracer(records:[]),watchHome:root.path)
        XCTAssertTrue(s.data.needsWelcome == true)
        XCTAssertFalse(s.data.monitor)
        XCTAssertNil(s.sweepTask)
        s.completeWelcome()
        XCTAssertTrue(s.watchedFolders.isEmpty)
        XCTAssertNil(s.data.needsWelcome)
        let again = Store(library:lib,tracer:Tracer(records:[]),watchHome:root.path)
        XCTAssertNil(again.data.needsWelcome)
        XCTAssertFalse(again.data.monitor)
        XCTAssertNil(again.sweepTask)
    }
    func testSelectedProjectKeepsWatchScopeAndNonExecutingFirstKey() async throws {
        let target = root.appendingPathComponent("work")
        try fm.createDirectory(at:target,withIntermediateDirectories:true)
        let f = try script("notes.command","touch no-run")
        try fm.moveItem(atPath:f.path,toPath:target.appendingPathComponent("notes.command").path)
        _ = try script("outside.command")
        let s = store()
        s.data.needsWelcome = true
        s.completeWelcome(folder:target)
        try await wait { s.sweepTask == nil }
        XCTAssertEqual(s.watchedFolders,[target.standardizedFileURL.path])
        XCTAssertEqual(s.data.items.count,1)
        XCTAssertTrue(s.data.pinned.first?.approved.isEmpty == true)
        XCTAssertTrue(s.data.history.isEmpty)
    }
    func testNewAssistantRegistrationRequiresReviewAndWorkspaceOptIn() throws {
        let s = store()
        var entry = Registration(path:try script("new.sh").path)
        entry.workspace = "Research"
        entry.pagePath = "/notes"; entry.port = 9111
        entry.monitor = Monitor(httpPath:"/health")
        try s.library.enqueue(entry)
        s.receive()
        let item = try XCTUnwrap(s.data.items.first)
        XCTAssertTrue(s.data.spaces.isEmpty && s.data.history.isEmpty && s.probed.isEmpty)
        XCTAssertNil(item.allowPortCheck)
        XCTAssertTrue(s.approve(item,try item.files.map(Script.read)))
        XCTAssertEqual(s.data.spaces.first?.toolIDs,[item.id])
        XCTAssertNil(s.data.activeSpace)
        XCTAssertNil(s.data.items.first?.suggestedSpace)
        XCTAssertNotNil(s.data.items.first?.baseline)
        XCTAssertTrue(s.data.history.isEmpty && s.processes.isEmpty)
        var other = Registration(path:try script("extra.sh").path)
        other.workspace = "Do not create"
        try s.library.enqueue(other);s.receive()
        let last = try XCTUnwrap(s.data.items.last)
        XCTAssertTrue(s.approve(last,try last.files.map(Script.read),acceptSpace:false))
        XCTAssertEqual(s.data.spaces.count,1)
        XCTAssertEqual(try s.library.load().version,4)
    }
    func testPreviousVersionKeepsApprovalsWhenV4IsNeeded() throws {
        let s = store(), item = try script("existing.sh")
        s.data.version = 3; s.data.items = [item]; s.data.pin([item.id])
        try s.library.save(s.data)
        let prior = try Data(contentsOf:s.library.catalog)
        let old = store()
        XCTAssertFalse(old.pending(item)); XCTAssertNil(old.data.needsWelcome)
        XCTAssertEqual(old.watchedFolders,[root.path])
        old.data.completionAlerts = false
        XCTAssertTrue(old.save())
        XCTAssertEqual(prior,try Data(contentsOf:s.library.folder.appendingPathComponent("catalog.before-v4.json")))
        let after = try old.library.load()
        XCTAssertEqual(after.pinned,s.data.pinned); XCTAssertEqual(after.version,4)
        XCTAssertEqual(after.items.first?.approved,item.approved)
        XCTAssertNoThrow(try after.pinned[0].validateTrust())
    }
    func testDragRejectsStaleSpaceAndRecentDoesNotChangeOrder() throws {
        let s = store()
        s.data.items = try (1...9).map { try script("\($0).sh") }
        let ids = s.data.items.map(\.id)
        s.data.pin(ids)
        let drag = s.dragValue(s.data.items[0])
        XCTAssertTrue(s.reorder([drag],to:6))
        XCTAssertEqual(s.data.pinned[6].id,ids[0])
        let ordered = s.data.pinned
        s.mark(s.data.items[1]); s.mark(s.data.items[4])
        XCTAssertEqual(s.recentKeys.first?.id,ids[4])
        XCTAssertEqual(s.data.pinned,ordered)
        try s.data.updateSpace(id:nil,name:"Desk",members:ids)
        XCTAssertFalse(s.reorder([drag],to:3))
        XCTAssertFalse(s.reorder([ids[0].uuidString],to:3))
        XCTAssertEqual(s.data.pinned.map(\.id),ids)
    }
    func testReportedDynamicResultAndFailedTaskDoNotLeakReceipt() async throws {
        let s = store()
        var t = try script("make.sh",#"""
        file="paper-$(date +%Y%m%d-%H%M%S).txt"
        printf 'sample' > "$TINYMAND_RESULT_DIR/$file"
        printf '%s\n' "$file" > "$TINYMAND_RESULT_FILE"
        """#)
        t.resultLocation = ResultLocation(path:root.path,kind:.folder)
        t.reportsResult = true
        s.data.items = [t]
        s.perform(t)
        try await wait { s.processes.isEmpty }
        let result = try XCTUnwrap(s.completedResult)
        XCTAssertEqual(result.change,.created)
        XCTAssertTrue(result.location.path.hasPrefix(root.path+"/paper-"))
        let channel = try XCTUnwrap(result.run.channel)
        XCTAssertFalse(fm.fileExists(atPath:channel.receipt.path))
        let attempt = s.beginResult(t)
        s.finishResult(attempt,success:false)
        XCTAssertNil(s.completedResult)
        XCTAssertFalse(fm.fileExists(atPath:try XCTUnwrap(attempt?.channel?.receipt.deletingLastPathComponent().path)))
    }
    func testLongTaskNoticesDoNotExposeFileOrRunDetails() {
        XCTAssertFalse(CompletionNotice.eligible(enabled:false,duration:200,cancelled:false))
        XCTAssertFalse(CompletionNotice.eligible(enabled:true,duration:14,cancelled:false))
        XCTAssertFalse(CompletionNotice.eligible(enabled:true,duration:90,cancelled:true))
        XCTAssertTrue(CompletionNotice.eligible(enabled:true,duration:15,cancelled:false))
        for failed in [true,false] { XCTAssertFalse(CompletionNotice.message(failed:failed).contains("/")) }
    }
    private func port() throws -> UInt16 {
        let fd = socket(AF_INET,SOCK_STREAM,0)
        defer { close(fd) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to:&a) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
                Darwin.bind(fd,$0,size) == 0 && getsockname(fd,$0,&size) == 0
            }
        }
        guard ok else { throw Issue("loopback") }
        return UInt16(bigEndian:a.sin_port)
    }

    private func setupFlow(_ store:Store) throws -> (Tool,Tool) {
        let port = try port()
        let code = """
        from http.server import HTTPServer, BaseHTTPRequestHandler
        import os
        class Local(BaseHTTPRequestHandler):
            def do_GET(self):
                ready = self.path == "/health" and os.path.exists("ready")
                with open("checked","a") as f: f.write(str(ready))
                self.send_response(204 if ready else 503)
                self.end_headers()
        HTTPServer(("127.0.0.1",\(port)),Local).serve_forever()
        """
        try Data(code.utf8).write(to:root.appendingPathComponent("local.py"))
        var web = try script("start.sh","exec /usr/bin/python3 -I local.py")
        web.port = port; web.pagePath = "/"; web.monitorConfig = Monitor(httpPath:"/health")
        let tail = try script("tail.sh","echo done >> finished")
        store.data.items = [web,tail]
        var flow = Tool.workflow("Sequence",steps:[web.id,tail.id],category:"Tests")
        flow.approved[flow.path] = try store.data.reviewToken(for:flow)
        store.data.items.append(flow)
        store.openWebPage = { _ in XCTFail("Workflows should not open browsers");return false }
        return (web,flow)
    }
    func testFlowWaitsForHTTPAndReusesOwnedService() async throws {
        let s = store()
        let (web,flow) = try setupFlow(s)
        s.startAction(flow,askWorkflow:{ _ in true })
        try await wait { self.fm.fileExists(atPath:self.root.appendingPathComponent("checked").path) }
        let child = try XCTUnwrap(s.processes[web.id])
        defer { if child.isRunning { child.terminate() } }
        let out = root.appendingPathComponent("finished")
        XCTAssertFalse(fm.fileExists(atPath:out.path))
        try Data().write(to:root.appendingPathComponent("ready"))
        try await wait { s.flows.isEmpty }
        XCTAssertEqual(try String(contentsOf:out,encoding:.utf8),"done\n")
        s.startAction(flow,askWorkflow:{ _ in true })
        try await wait { s.flows.isEmpty }
        XCTAssertTrue(s.processes[web.id] === child)
        XCTAssertEqual(s.data.usage(web).starts,1)
        XCTAssertEqual(try String(contentsOf:out,encoding:.utf8),"done\ndone\n")
        s.interrupt(web)
        try await wait { s.processes.isEmpty }
    }
    func testTimeoutAndCancellationLeaveServicesAndSkipNextStep() async throws {
        let s = store()
        let (web,flow) = try setupFlow(s)
        s.serviceTimeout = 2.5
        s.startAction(flow,askWorkflow:{ _ in true })
        defer { if let child=s.processes[web.id],child.isRunning { child.terminate() } }
        try await wait { s.flows.isEmpty }
        XCTAssertTrue(s.data.history.first?.failed == true)
        XCTAssertTrue(s.processes[web.id]?.isRunning == true)
        s.startAction(flow,askWorkflow:{ _ in true })
        try await wait { s.serviceWaits[web.id] != nil }
        s.flows[flow.id]?.cancel()
        try await wait { s.flows.isEmpty }
        XCTAssertTrue(s.processes[web.id]?.isRunning == true)
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("finished").path))
        s.interrupt(web)
        try await wait { s.processes.isEmpty }
    }
    func testUnrelatedServerIsNotReusedOrStopped() async throws {
        let s = store()
        let (web,flow) = try setupFlow(s)
        let server = Process()
        server.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        server.arguments = ["-I","local.py"]; server.currentDirectoryURL = root
        try server.run()
        defer { if server.isRunning { server.terminate() } }
        try await wait { LocalPort().check(port:web.port!) }
        s.startAction(flow,askWorkflow:{ _ in true })
        try await wait { s.flows.isEmpty }
        XCTAssertTrue(server.isRunning)
        XCTAssertEqual(s.data.usage(web).starts,0)
        XCTAssertTrue(s.data.history.first?.failed == true)
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("finished").path))
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("checked").path))
    }
}
