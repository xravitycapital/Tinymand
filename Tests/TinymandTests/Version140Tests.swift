import XCTest
import SwiftUI
@testable import HubCore
@testable import TapRow

@MainActor final class Version140Tests:XCTestCase {
    private var root:URL!
    private let fm = FileManager.default
    private var report:URL { root.appendingPathComponent("weekly.csv") }
    override func setUp() async throws {
        _ = NSApplication.shared
        root = fm.temporaryDirectory.appendingPathComponent("run-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDown() async throws { try fm.removeItem(at:root) }
    private func script(_ body:String, name:String = "demo.sh") throws -> Tool {
        let url = root.appendingPathComponent(name)
        try Data(("#!/bin/sh\n"+body+"\n").utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        var t = Tool(path:url.path,title:"Weekly report",category:"Reports")
        t.resultLocation = ResultLocation(path:report.path,kind:.file)
        t.approved[url.path] = try Script.read(url.path).digest
        t.favorite = true
        return t
    }
    private func store() -> Store {
        Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false,
              tracer:Tracer(records:[]),watchHome:root.path)
    }
    private func wait(_ s:Store) async throws {
        let end = Date().addingTimeInterval(12)
        while (!s.processes.isEmpty || !s.flows.isEmpty) && Date() < end { try await Task.sleep(for:.milliseconds(25)) }
        XCTAssertTrue(s.processes.isEmpty && s.flows.isEmpty)
    }
    private func run(_ t:Tool,_ s:Store) async throws -> HubCore.Record {
        let old = s.lastStart(t.id)?.id
        s.perform(t); try await wait(s)
        let entry = try XCTUnwrap(s.lastStart(t.id))
        XCTAssertNotEqual(old,entry.id)
        return entry
    }
    func testRealRunsSurviveRestartButCannotClaimLaterOverwrites() async throws {
        let t = try script("echo row >> weekly.csv")
        let s = store()
        s.data.items = [t]; s.data.keepLogs = false
        let first = try await run(t,s)
        XCTAssertEqual(first.outcome,.success)
        XCTAssertNotNil(first.startedAt)
        XCTAssertEqual(first.outputState(for:t).state,.created)
        XCTAssertEqual(first.runFile?.name,"weekly.csv")
        XCTAssertNotNil(first.runFile?.modified)
        let reopened = store()
        let same = try XCTUnwrap(reopened.lastStart(t.id))
        XCTAssertEqual(same.id,first.id)
        XCTAssertEqual(same.outputState(for:t).file,t.resultLocation)
        let second = try await run(t,reopened)
        XCTAssertNotEqual(first.id,second.id)
        XCTAssertEqual(second.outputState(for:t).state,.updated)
        XCTAssertEqual(first.outputState(for:t).state,.replaced)
        XCTAssertNil(first.outputState(for:t).file)
        try Data("later".utf8).write(to:report,options:.atomic)
        XCTAssertEqual(second.outputState(for:t).state,.replaced)
        try fm.removeItem(at:report)
        XCTAssertEqual(second.outputState(for:t).state,.missing)
        XCTAssertNil(second.outputState(for:t).file)
    }
    func testSameSizeContentWithRestoredModificationTimeCannotInheritStamp() async throws {
        let t = try script("printf abcd > weekly.csv")
        let s = store(); s.data.items = [t]
        let original = try await run(t,s)
        let modified = try XCTUnwrap(original.runFile?.modified)
        try Data("efgh".utf8).write(to:report,options:.atomic)
        try fm.setAttributes([.modificationDate:modified],ofItemAtPath:report.path)
        XCTAssertEqual(original.outputState(for:t).state,.replaced)
    }
    func testSuccessWithoutOutputAndFailureWithPartialFileAreDifferent() async throws {
        let t = try script("if test -f fail; then echo partial > weekly.csv; exit 7; fi\nexit 0")
        let s = store(); s.data.items = [t]
        let missing = try await run(t,s)
        XCTAssertEqual(missing.outcome,.success)
        XCTAssertEqual(missing.outputState(for:t).state,.missing)
        try Data("old".utf8).write(to:report)
        let same = try await run(t,s)
        XCTAssertEqual(same.outputState(for:t).state,.unchanged)
        XCTAssertNil(same.outputState(for:t).file)
        try Data().write(to:root.appendingPathComponent("fail"))
        let failed = try await run(t,s)
        XCTAssertEqual(failed.outcome,.failure); XCTAssertNil(failed.runFile)
        XCTAssertNil(s.completedResult); XCTAssertEqual(failed.outputState(for:t).state,.unverified)
    }
    func testDynamicResultsBindToRunAndHandleDuplicateReceipts() async throws {
        var t = try script(#"""
        if ! test -f weekly.csv; then echo row > weekly.csv; fi
        echo weekly.csv > "$TINYMAND_RESULT_FILE"
        """#)
        t.resultLocation = ResultLocation(path:root.path,kind:.folder); t.reportsResult = true
        let s = store(); s.data.items = [t]
        let first = try await run(t,s)
        XCTAssertEqual(first.outputState(for:t).file?.path,report.path)
        let second = try await run(t,s)
        XCTAssertEqual(second.outputState(for:t).state,.unchanged)
        XCTAssertNil(second.outputState(for:t).file)
        XCTAssertEqual(first.outputState(for:t).file?.path,report.path)
        let restored = try XCTUnwrap(store().lastStart(t.id))
        XCTAssertEqual(restored.id,second.id)
        XCTAssertEqual(restored.outputState(for:t).state,.unchanged)
        var other = t; other.reportsResult = nil
        XCTAssertNil(first.outputState(for:other).file)
        other = t; other.resultLocation = .init(path:root.path+"/else",kind:.folder)
        XCTAssertEqual(first.outputState(for:other).state,.unverified)
    }
    func testFolderOnlyAndInvalidReceiptDoNotImplyFiles() async throws {
        var t = try script(#"if test -n "$TINYMAND_RESULT_FILE"; then echo ../x > "$TINYMAND_RESULT_FILE"; fi"#)
        t.resultLocation = .init(path:root.path,kind:.folder)
        let s = store(); s.data.items = [t]
        let folder = try await run(t,s)
        XCTAssertEqual(folder.outputState(for:t).state,.folder)
        XCTAssertNil(folder.outputState(for:t).file)
        t.reportsResult = true; s.data.items = [t]
        let rejected = try await run(t,s)
        XCTAssertEqual(rejected.outcome,.success)
        XCTAssertEqual(rejected.outputState(for:t).state,.unverified)
    }
    func testTerminalReceiptAndCancellationKeepLaunchIdentity() async throws {
        var t = try script("exit 0"); t.mode = .terminal
        let s = store(); s.data.items = [t]
        for code in [0,130,7] {
            let receipt = root.appendingPathComponent(UUID().uuidString)
            s.terminals[t.id] = TerminalTask(tool:t,action:.start,receipt:receipt,resultRun:s.beginResult(t))
            s.mark(t); s.log(.init(tool:t,action:.start,result:"已交给终端"))
            let sent = try XCTUnwrap(s.lastStart(t.id))
            XCTAssertEqual(sent.outcome,.unknown)
            try Data("rows-\(code)".utf8).write(to:report)
            try Data("exit \(code)".utf8).write(to:receipt)
            s.pollTerminals()
            let completed = try XCTUnwrap(s.lastStart(t.id))
            XCTAssertEqual(sent.id,completed.id)
            XCTAssertEqual(completed.outcome,code == 0 ? .success : code == 130 ? .cancelled : .failure)
            XCTAssertEqual(completed.outputState(for:t).file != nil,code == 0)
            if code == 130 { XCTAssertNotEqual(s.live(t),.success) }
        }
        XCTAssertEqual(s.data.history.count,3)
        XCTAssertEqual(Set(s.data.history.map(\.id)).count,3)
    }
    func testSameTitleNoCrossMatchAndNoStopOrServiceConfusion() async throws {
        let first = try script("echo row > weekly.csv"), other = try script("exit 0",name:"other.sh")
        let s = store(); s.data.items = [first,other]
        let entry = try await run(first,s)
        s.log(.init(tool:first,action:.stop,result:"已关闭"))
        XCTAssertEqual(s.lastStart(first.id)?.id,entry.id)
        XCTAssertNil(s.lastStart(other.id))
        XCTAssertNil(entry.outputState(for:other).file)
        var service = first; service.port = 8021
        XCTAssertNil(entry.outputState(for:service).file)
        XCTAssertNil(s.beginResult(service))
        s.probed = [first.id]; XCTAssertEqual(s.live(service),.offline)
    }
    func testWorkflowAndStepGetDifferentIDsOnlyStepHasFile() async throws {
        let t = try script("echo row > weekly.csv")
        let s = store(); s.data.items = [t]
        var flow = Tool.workflow("Report workflow",steps:[t.id],category:"Reports")
        flow.approved[flow.path] = try s.data.reviewToken(for:flow)
        s.data.items.append(flow)
        s.startAction(flow,askWorkflow:{ _ in true }); try await wait(s)
        let child = try XCTUnwrap(s.lastStart(t.id)), parent = try XCTUnwrap(s.lastStart(flow.id))
        XCTAssertNotEqual(child.id,parent.id)
        XCTAssertEqual(child.outputState(for:t).state,.created)
        XCTAssertNil(parent.runFile)
    }
    func testLegacyRowsNoGuessedFilesAndHistoryExcludedFromSharing() async throws {
        let t = try script("echo demo > weekly.csv")
        let legacy = HubCore.Record(tool:t,action:.start,result:"执行成功")
        let old = try JSONDecoder().decode(HubCore.Record.self,from:JSONEncoder().encode(legacy))
        XCTAssertEqual(old.began,old.date)
        XCTAssertEqual(old.outputState(for:t).state,.unverified)
        XCTAssertEqual(HubCore.Record(tool:t,action:.start,result:"终端状态未知").outcome,.unknown)
        let s = store(); s.data.items = [t]
        let record = try await run(t,s)
        let backup = try ManualBackup(s.data).catalog
        XCTAssertTrue(backup.history.isEmpty)
        let layout = try HubCore.Layout(s.data,onlyFavorites:true)
        let text = String(decoding:try JSONEncoder().encode(layout),as:UTF8.self)
        XCTAssertFalse(text.contains(record.id.uuidString)); XCTAssertFalse(text.contains("weekly.csv"))
        s.data.history = []; s.save()
        XCTAssertNil(store().lastStart(t.id))
    }
    func testCompetingOutputsAndFailedLaunchCleanup() async throws {
        let t = try script("exit 0")
        var u = try script("exit 0",name:"other.sh")
        let s = store(); s.data.items = [t,u]
        let a = s.beginResult(t), b = s.beginResult(u)
        try Data("which writer".utf8).write(to:report)
        XCTAssertEqual(s.finishResult(a,success:true)?.state,.unverified)
        XCTAssertEqual(s.finishResult(b,success:true)?.state,.unverified)
        XCTAssertTrue(s.outputWriters.isEmpty && s.ambiguousOutputs.isEmpty)
        u.reportsResult = true; u.resultLocation = .init(path:root.path,kind:.folder)
        s.data.items = [t,u]
        let fixed = s.beginResult(t), dynamic = s.beginResult(u)
        XCTAssertTrue(s.ambiguousOutputs.contains(t.id))
        s.endResult(dynamic)
        try Data("new contents".utf8).write(to:report)
        XCTAssertEqual(s.finishResult(fixed,success:true)?.state,.unverified)
        XCTAssertTrue(s.outputWriters.isEmpty && s.ambiguousOutputs.isEmpty)
        let separate = s.beginResult(t)
        try Data("alone".utf8).write(to:report)
        XCTAssertEqual(s.finishResult(separate,success:true)?.state,.updated)
    }
    func testTimestampAndReusedNameDoNotProveOutput() async throws {
        let t = try script("exit 0")
        let now = Date()
        try Data("old".utf8).write(to:report)
        try fm.setAttributes([.modificationDate:now.addingTimeInterval(-604800)],ofItemAtPath:report.path)
        let place = try XCTUnwrap(t.resultLocation)
        let evidence = RunFile(configuration:place,dynamic:false,target:place,before:.missing,after:place.snapshot(),began:now)
        XCTAssertEqual(evidence.state,.unverified)
        let brief = RunTime.brief(now,now:now)
        XCTAssertTrue(brief.contains(L("今天")))
        XCTAssertFalse(RunTime.brief(now.addingTimeInterval(-172800),now:now).contains(L("今天")))
    }
}
