import Darwin
import SwiftUI
import XCTest
@testable import HubCore
@testable import TapRow

@MainActor final class PersonalRemoteTests:XCTestCase {
    private var root:URL!
    private let fm = FileManager.default
    override func setUp() async throws {
        _ = NSApplication.shared
        root = fm.temporaryDirectory.appendingPathComponent("TinyTest-" + UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDown() async throws { try fm.removeItem(at:root) }
    private func fixture(_ body:String = "exit 0",name:String = "start.sh") throws -> Tool {
        let url = root.appendingPathComponent(name)
        try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        var item = Tool(path:url.path,title:"Demo",category:"Demo")
        item.approved[item.path] = try Script.read(item.path).digest
        item.favorite = true
        return item
    }
    private func makeStore(_ item:Tool, refresh:Bool = false) throws -> Store {
        let library = Library(folder:root.appendingPathComponent("TestLibrary"))
        var catalog = Catalog()
        catalog.monitor = false
        catalog.items = [item]
        try library.save(catalog)
        let store = Store(library:library,refreshEnabled:refresh,tracer:Tracer(records:[]),watchHome:root.path)
        store.openWebPage = { _ in XCTFail("Unexpected browser navigation"); return false }
        return store
    }
    private func wait(_ timeout:TimeInterval = 10,line:UInt = #line,_ ok:()->Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !ok() && Date() < deadline { try await Task.sleep(nanoseconds:40_000_000) }
        XCTAssertTrue(ok(),line:line)
    }
    private func localPort() throws -> UInt16 {
        let fd = socket(AF_INET,SOCK_STREAM,0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to:&address) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
                Darwin.bind(fd,$0,size) == 0 && getsockname(fd,$0,&size) == 0
            }
        }
        guard ok else { throw Issue("loopback binding") }
        return UInt16(bigEndian:address.sin_port)
    }
    private func webTool() throws -> Tool {
        let port = try localPort()
        let source = """
        from http.server import BaseHTTPRequestHandler, HTTPServer
        import os
        class Local(BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(204 if self.path == '/health' and os.path.exists('ready') else 503)
                self.end_headers()
        HTTPServer(('127.0.0.1', \(port)),Local).serve_forever()
        """
        try Data(source.utf8).write(to:root.appendingPathComponent("fixture.py"))
        var item = try fixture("exec /usr/bin/python3 -I fixture.py")
        item.port = port
        item.pagePath = "/desk"
        item.monitorConfig = Monitor(httpPath:"/health")
        return item
    }

    func testOneTapSurvivesHiddenPadAndHTTP503ThenOpensOnce() async throws {
        let item = try webTool(), store = try makeStore(item,refresh:true)
        var pages = [URL]()
        store.openWebPage = { pages.append($0); return true }
        try await wait { store.checkedAt != nil }
        XCTAssertEqual(store.control(item),.startPage)
        store.from(.pad) { store.pressShown(item,intent:.startPage,reviewOnly:false,pad:true) }
        let child = try XCTUnwrap(store.processes[item.id])
        defer { if child.isRunning { child.terminate() } }
        XCTAssertEqual(store.control(item),.wait)
        store.pressShown(item,intent:.startPage,reviewOnly:false,pad:true)
        XCTAssertTrue(child === store.processes[item.id])
        try await wait { store.observations[item.id]?.status == 503 }
        XCTAssertTrue(store.isFollowing)
        XCTAssertTrue(pages.isEmpty)
        XCTAssertEqual(store.control(item),.wait)
        try Data().write(to:root.appendingPathComponent("ready"))
        try await wait { pages.count == 1 }
        XCTAssertEqual(pages,[try XCTUnwrap(item.localPage)])
        XCTAssertEqual(store.control(item),.openPage)
        XCTAssertTrue(store.canOfferClose(item))
        store.refreshStatus()
        try await wait { !store.checking }
        XCTAssertEqual(pages.count,1)
        store.pressShown(item,intent:.openPage,reviewOnly:false,pad:true)
        try await wait { pages.count == 2 }
        XCTAssertTrue(child === store.processes[item.id])
        XCTAssertEqual(store.data.usage(item).total,1)
        store.interrupt(item)
        try await wait { store.processes.isEmpty && store.stopChecks.isEmpty && !store.checking }
        XCTAssertEqual(pages.count,2)
    }

    func testOccupiedForeignPortCannotLaunchStopOrOpen() async throws {
        let item = try webTool(), store = try makeStore(item)
        let p = Process()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        p.currentDirectoryURL = root
        p.arguments = ["-I","fixture.py"]
        try p.run()
        defer { if p.isRunning { p.terminate() } }
        let port = try XCTUnwrap(item.port)
        try await wait { LocalPort().check(port:port) }
        store.perform(item)
        XCTAssertEqual(store.pageIssues[item.id],.conflict)
        XCTAssertTrue(store.processes.isEmpty)
        let probe = await WebProbe.inspect(item,root:nil,previous:nil)
        XCTAssertNil(probe.owner)
        XCTAssertNil(probe.report.status)
        store.acceptWebProbe(item,probe,token:nil)
        XCTAssertEqual(store.control(item),.diagnose)
        XCTAssertFalse(store.canOfferClose(item))
        XCTAssertTrue(store.data.history.isEmpty)
        XCTAssertTrue(p.isRunning)
    }

    func testTimeoutNoLateOpenAndChangingScriptInvalidatesLaunch() throws {
        let item = try webTool(), store = try makeStore(item)
        let script = try Script.read(item.path)
        store.trackPageStart(item,script:script)
        let token = try XCTUnwrap(store.pageRequests[item.id]?.token)
        let report = Observation(listening:true,status:200,requestedHTTP:true)
        let probe = WebProbe(report:report,owner:nil)
        store.expirePages(now:Date().addingTimeInterval(65))
        store.acceptWebProbe(item,probe,token:token)
        XCTAssertEqual(store.pageIssues[item.id],.timeout)
        XCTAssertEqual(store.control(item),.diagnose)
        XCTAssertFalse(store.busy(item))
        store.trackPageStart(item,script:script)
        store.data.items[0].pagePath = "/other"
        store.expirePages()
        XCTAssertTrue(store.pageRequests.isEmpty)
    }

    func testSelfOpeningScriptsAndUserOptOut() throws {
        var item = try webTool()
        let script = try Script.read(item.path)
        XCTAssertTrue(item.shouldOpenPage(after:script))
        for command in ["open http://127.0.0.1:4567", "/usr/bin/open \"$URL\"", "python -m webbrowser URL","npm run dev -- --open"] {
            XCTAssertFalse(item.shouldOpenPage(after:Script.describe(path:item.path,source:command,executable:true)))
        }
        item.scriptOpensPage = true
        XCTAssertFalse(item.shouldOpenPage(after:script))
        XCTAssertFalse(item.pageReady(Observation(listening:true)))
        XCTAssertFalse(item.pageReady(Observation(listening:true,status:302,requestedHTTP:true)))
        XCTAssertTrue(item.pageReady(Observation(listening:true,status:200,requestedHTTP:true)))
        item.pagePath = nil
        XCTAssertFalse(item.shouldOpenPage(after:script))
        let store = try makeStore(item)
        store.online.insert(item.id)
        XCTAssertEqual(store.control(item),.guidance)
    }

    func testRepairOnPadIsAtomicAndKeepsWorkspacesHistoryAndUsage() throws {
        var item = try fixture("touch should-not-run")
        item.keyTitle = "Key"
        item.stopIdentity = StopIdentity(programs:["python3"],arguments:["old"])
        let store = try makeStore(item)
        try store.data.updateSpace(id:nil,name:"Work",members:[item.id])
        try store.data.updateSpace(id:nil,name:"Writing",members:[item.id])
        store.data.record(Record(tool:item,action:.start,result:"earlier"))
        store.data.markUsed(item,.start)
        let spaces = store.data.spaces
        let moved = root.appendingPathComponent("moved.command").path
        try fm.moveItem(atPath:item.path,toPath:moved)
        store.facts = ToolFacts.collect([item])
        XCTAssertEqual(store.control(item),.diagnose)
        store.from(.pad) { store.pressShown(item,intent:.diagnose,reviewOnly:false,pad:true) }
        guard case .diagnosis(_,let report,_)? = store.sheet else { return XCTFail("Expected a diagnosis") }
        XCTAssertEqual(store.host,.pad)
        XCTAssertTrue(report.missingFiles)
        let repair = try ScriptRepair(item,start:moved,stop:nil,in:store.data)
        XCTAssertTrue(repair.candidate.approved.isEmpty)
        XCTAssertEqual(store.currentRecord(item.id),item)
        store.commitRepair(repair)
        let saved = try store.library.load()
        let fixed = try XCTUnwrap(saved.items.first)
        XCTAssertEqual(fixed.id,item.id)
        XCTAssertEqual(fixed.path,moved)
        XCTAssertEqual(fixed.keyTitle,item.keyTitle)
        XCTAssertEqual(saved.spaces,spaces)
        XCTAssertEqual(saved.pinned.first?.id,item.id)
        XCTAssertEqual(saved.history.map(\.result),["earlier"])
        XCTAssertEqual(saved.usage(fixed).total,1)
        XCTAssertNil(fixed.stopIdentity)
        XCTAssertNoThrow(try Script.verified(fixed))
        XCTAssertTrue(store.processes.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("should-not-run").path))
    }

    func testMovedAfterOpeningPadDoesNotRunOrLoseApproval() throws {
        let item = try fixture(), store = try makeStore(item)
        try fm.moveItem(atPath:item.path,toPath:item.path + ".moved")
        store.from(.pad) { store.remoteAction(item) }
        guard case .diagnosis? = store.sheet else { return XCTFail("No repair entry") }
        XCTAssertEqual(store.control(item),.diagnose)
        XCTAssertTrue(store.dismissPadStep())
        XCTAssertTrue(store.data.history.isEmpty)
        XCTAssertEqual(store.data.items,[item])
    }

    func testReplacementReviewRejectsTamperingDuplicatesAndStaleTools() throws {
        let item = try fixture(), replacement = try fixture(name:"new.sh")
        var catalog = Catalog()
        catalog.items = [item]
        let repair = try ScriptRepair(item,start:replacement.path,stop:nil,in:catalog)
        var duplicate = catalog
        duplicate.items.append(replacement)
        XCTAssertThrowsError(try repair.confirmed(in:duplicate))
        XCTAssertThrowsError(try ScriptRepair(item,start:replacement.path,stop:nil,in:duplicate))
        var changed = catalog
        changed.items[0].mode = .terminal
        XCTAssertThrowsError(try repair.confirmed(in:changed))
        try Data("#!/bin/sh\nexit 4".utf8).write(to:URL(fileURLWithPath:replacement.path))
        XCTAssertThrowsError(try repair.confirmed(in:catalog))
        XCTAssertEqual(catalog.items,[item])
    }

    func testReplacingStopScriptReviewsBothAndForgetsObsoleteCredentials() throws {
        var item = try fixture()
        let stop = try fixture(name:"end.sh")
        item.stopPath = root.appendingPathComponent("old-stop.sh").path
        item.approved[item.stopPath!] = "old"
        var catalog = Catalog()
        catalog.items = [item]
        let proposal = try ScriptRepair(item,start:item.path,stop:stop.path,in:catalog)
        XCTAssertEqual(proposal.scripts.count,2)
        let saved = try proposal.confirmed(in:catalog).items[0]
        XCTAssertNil(saved.approved[item.stopPath!])
        XCTAssertNoThrow(try Script.verified(saved))
    }

    func testAdvisoryIsNotABlockerAndHelpHasNoPathSourceOrOutput() throws {
        var item = try fixture("/missing/node --token=secret")
        item.note = "API_KEY=neverInclude"
        let report = Readiness.inspect(item)
        XCTAssertFalse(report.preventsLaunch)
        XCTAssertEqual(report.missing,["node"])
        XCTAssertNotNil(report.possibleDependency)
        let text = report.helpText(for:item,web:nil)
        for secret in [root.path,"secret","neverInclude","API_KEY","/missing"] { XCTAssertFalse(text.contains(secret)) }
        let store = try makeStore(item)
        store.facts = ToolFacts.collect([item])
        XCTAssertEqual(store.control(item),.run)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:item.path)
        XCTAssertTrue(Readiness.inspect(item).preventsLaunch)
        try Data("#!/absent/test-interpreter\nexit 0".utf8).write(to:URL(fileURLWithPath:item.path))
        XCTAssertTrue(Readiness.inspect(item).missingInterpreter)
    }

    func testRealResultChangesFailureAndMissingFile() async throws {
        var item = try fixture("if [ -e fail ]; then echo partial > report.txt; exit 2; fi\nif [ -e skip ]; then exit 0; fi\necho test >> report.txt")
        let file = root.appendingPathComponent("report.txt")
        item.resultLocation = ResultLocation(path:file.path,kind:.file)
        let store = try makeStore(item)
        store.perform(item)
        try await wait { store.processes.isEmpty }
        XCTAssertEqual(store.completedResult?.change,.created)
        store.perform(item)
        try await wait { store.processes.isEmpty }
        XCTAssertEqual(store.completedResult?.change,.updated)
        try Data().write(to:root.appendingPathComponent("skip"))
        store.perform(item)
        try await wait { store.processes.isEmpty }
        XCTAssertEqual(store.completedResult?.change,.unchanged)
        try fm.removeItem(at:file)
        XCTAssertEqual(store.completedResult?.change,.missing)
        store.perform(item)
        try await wait { store.processes.isEmpty }
        XCTAssertEqual(store.completedResult?.change,.missing)
        try Data().write(to:root.appendingPathComponent("fail"))
        store.perform(item)
        try await wait { store.processes.isEmpty }
        XCTAssertNil(store.completedResult)
        XCTAssertTrue(store.data.history.first?.failed == true)
        XCTAssertEqual(try store.library.load().items.first?.resultLocation,item.resultLocation)
    }

    func testResultRejectsSymlinksAndNeverClaimsFolderContents() throws {
        let folder = ResultLocation(path:root.path,kind:.folder)
        let before = folder.snapshot()
        let target = try fixture()
        XCTAssertTrue(folder.available)
        XCTAssertEqual(folder.change(since:before,now:folder.snapshot()),.folder)
        let alias = root.appendingPathComponent("linked")
        try fm.createSymbolicLink(atPath:alias.path,withDestinationPath:target.path)
        let result = ResultLocation(path:alias.path,kind:.file)
        XCTAssertFalse(result.available)
        XCTAssertEqual(result.snapshot(),.unavailable)
    }

    func testPrivateSettingsExcludedFromKitAndLayoutAndOldCatalogDecodes() throws {
        var item = try fixture()
        var old = Catalog()
        old.items = [item]
        let encoded = try JSONEncoder().encode(old)
        let loaded = try JSONDecoder().decode(Catalog.self,from:encoded)
        XCTAssertNil(loaded.items[0].resultLocation)
        XCTAssertNil(loaded.items[0].scriptOpensPage)
        try loaded.items[0].validateTrust()
        item.scriptOpensPage = true
        item.pagePath = "/secret-page"
        item.port = 8765
        item.resultLocation = ResultLocation(path:"/local/secret-report.txt",kind:.file)
        old.items = [item]
        let kit = try ToolKit(catalog:old,selection:[item.id],name:"Demo")
        for bytes in [try JSONEncoder().encode(kit),try JSONEncoder().encode(Layout(old))] {
            let text = String(decoding:bytes,as:UTF8.self)
            for key in ["secret-page","secret-report","scriptOpensPage","resultLocation",root.path,"8765"] {
                XCTAssertFalse(text.contains(key))
            }
        }
    }
}

extension PersonalRemoteTests {
    func testConfirmedStopClearsStartupTimeoutWithoutReopening() throws {
        let item = try webTool(), store = try makeStore(item)
        store.pageIssues[item.id] = .timeout
        store.interrupted.insert(item.id)
        XCTAssertEqual(store.control(item),.wait)
        XCTAssertEqual(store.live(item),.closing)
        XCTAssertFalse(store.canOfferClose(item))
        store.interrupted.remove(item.id)
        store.stopChecks[item.id] = Date()
        store.observations[item.id] = Observation(listening:false,requestedHTTP:true)
        store.probed.insert(item.id)
        store.finishChecks(store.observations)
        XCTAssertNil(store.pageIssues[item.id])
        XCTAssertEqual(store.live(item),.offline)
        XCTAssertEqual(store.control(item),.startPage)
        XCTAssertTrue(store.pageRequests.isEmpty)
    }

    func testNamingFutureResultsStaysInsideChosenDirectory() throws {
        let folder = ResultLocation(path:root.path,kind:.folder)
        let output = try XCTUnwrap(folder.file(named:"weekly report.pdf"))
        XCTAssertEqual(output.snapshot(),.missing)
        XCTAssertEqual(output.path,root.appendingPathComponent("weekly report.pdf").path)
        for name in ["", " ", ".", "..", "../outside", "/tmp/test","sub/report", "new\nname"] {
            XCTAssertNil(folder.file(named:name))
        }
    }

    func testStaleWebRequestAndReplacedScriptDoNotOpen() throws {
        let item = try webTool(), store = try makeStore(item)
        let file = try Script.read(item.path)
        let owner = try XCTUnwrap(ProcessWitness(getpid()))
        let probe = WebProbe(report:Observation(listening:true,status:204,requestedHTTP:true),owner:owner)
        store.trackPageStart(item,script:file)
        let first = try XCTUnwrap(store.pageRequests[item.id]?.token)
        store.trackPageStart(item,script:file)
        let second = try XCTUnwrap(store.pageRequests[item.id]?.token)
        store.acceptWebProbe(item,probe,token:first)
        XCTAssertEqual(store.pageRequests[item.id]?.token,second)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to:URL(fileURLWithPath:item.path))
        store.acceptWebProbe(item,probe,token:second)
        XCTAssertTrue(store.changed.contains(item.id))
        XCTAssertTrue(store.pageRequests.isEmpty)
        XCTAssertFalse(store.canOfferClose(item))
    }

    func testScriptOpeningPageItselfLeavesWorkingOpenButton() throws {
        var item = try webTool()
        item.scriptOpensPage = true
        let store = try makeStore(item)
        store.trackPageStart(item,script:try Script.read(item.path))
        let token = try XCTUnwrap(store.pageRequests[item.id]?.token)
        let probe = WebProbe(report:Observation(listening:true,status:204,requestedHTTP:true),owner:ProcessWitness(getpid()))
        store.observations[item.id] = probe.report
        store.acceptWebProbe(item,probe,token:token)
        XCTAssertTrue(store.pageRequests.isEmpty)
        XCTAssertEqual(store.control(item),.openPage)
        var opened = [URL]()
        store.openWebPage = { opened.append($0); return true }
        store.requestPage(item)
        let explicit = try XCTUnwrap(store.pageRequests[item.id]?.token)
        store.acceptWebProbe(item,probe,token:explicit)
        store.acceptWebProbe(item,probe,token:explicit)
        XCTAssertEqual(opened,[try XCTUnwrap(item.localPage)])
    }

    func testTerminalExitReceiptNeedsSuccessForAResult() throws {
        var item = try fixture()
        item.mode = .terminal
        let output = root.appendingPathComponent("output.txt")
        item.resultLocation = ResultLocation(path:output.path,kind:.file)
        let store = try makeStore(item)
        for status in [0,1,130] {
            let receipt = root.appendingPathComponent(UUID().uuidString)
            store.terminals[item.id] = TerminalTask(tool:item,action:.start,receipt:receipt,resultRun:store.beginResult(item))
            try Data("output-\(status)".utf8).write(to:output)
            try Data("exit \(status)".utf8).write(to:receipt)
            store.pollTerminals()
            XCTAssertEqual(store.completedResult?.change,status == 0 ? .created : nil)
        }
    }

    func testSamePortReservedAcrossWorkspacesBeforeServiceListens() throws {
        let item = try webTool(), store = try makeStore(item)
        var second = try fixture(name:"other.sh")
        second.port = item.port
        second.pagePath = "/other"
        store.data.items.append(second)
        store.trackPageStart(item,script:try Script.read(item.path))
        XCTAssertFalse(store.canStartPage(second))
        XCTAssertEqual(store.pageIssues[second.id],.conflict)
        XCTAssertNotNil(store.pageRequests[item.id])
        XCTAssertTrue(store.processes.isEmpty)
    }
}
