import XCTest
import SwiftUI
@testable import TapRow
@testable import HubCore

/// First-run and first-use flows against a temporary library. Never touches the user's data.
@MainActor final class FlowTests: XCTestCase {
    private var root: URL!
    override func setUp() async throws {
        _ = NSApplication.shared
        root = FileManager.default.temporaryDirectory.appendingPathComponent("TinymandFlow-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDown() async throws { try FileManager.default.removeItem(at:root) }
    private func store() -> Store { Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false) }
    private func script(_ name:String,_ body:String = "echo ok") throws -> URL {
        let url = root.appendingPathComponent("tools/" + name)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(("#!/bin/bash\n" + body + "\n").utf8).write(to:url)
        try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:url.path)
        return url
    }
    private func wait(_ limit:TimeInterval = 15,line:UInt = #line,_ ready:() -> Bool) async throws {
        let end = Date().addingTimeInterval(limit)
        while !ready() && Date() < end { try await Task.sleep(nanoseconds:30_000_000) }
        XCTAssertTrue(ready(),line:line)
    }

    func testFirstSearchFillsPadWithoutConfirmingAnything() async throws {
        for i in 1...8 { _ = try script("p\(i)/tool\(i).command") }
        _ = try script("setup/安装环境.command")
        let s = store()
        s.startSweep(roots:[root.appendingPathComponent("tools")])
        try await wait { s.sweepTask == nil }
        XCTAssertEqual(s.data.items.count,9)
        XCTAssertEqual(s.data.pinned.count,6)
        XCTAssertEqual(s.discovery?.placed,6)
        XCTAssertFalse(s.data.pinned.contains { $0.path.contains("安装") })
        XCTAssertTrue(s.data.items.allSatisfy { $0.approved.isEmpty && $0.mode == .terminal })
        XCTAssertTrue(s.data.history.isEmpty)
    }
    func testLaterSearchLeavesExistingPadAlone() async throws {
        let s = store()
        s.addFiles([try script("mine.command")],toPad:true)
        _ = try script("later/new.command")
        s.startSweep(roots:[root.appendingPathComponent("tools")])
        try await wait { s.sweepTask == nil }
        XCTAssertEqual(s.data.items.count,2)
        XCTAssertEqual(s.data.pinned.count,1)
    }
    func testConfirmingNeverRunsAndNextPressDoes() async throws {
        let marker = root.appendingPathComponent("ran")
        let url = try script("write.sh","touch '\(marker.path)'")
        let s = store()
        s.addFiles([url],toPad:true)
        let tool = try XCTUnwrap(s.data.pinned.first)
        var opened = 0
        s.openRemote = { opened += 1 }
        s.from(.pad) { s.remoteAction(tool) }
        guard case .review(_,let files)? = s.sheet else { return XCTFail("Expected first-use check") }
        XCTAssertEqual(s.host,.pad); XCTAssertEqual(opened,1)
        XCTAssertTrue(s.approve(tool,files))
        XCTAssertNotNil(s.sheet)
        try await Task.sleep(nanoseconds:300_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath:marker.path))
        XCTAssertTrue(s.processes.isEmpty)
        s.sheet = nil
        let confirmed = try XCTUnwrap(s.data.pinned.first)
        s.from(.pad) { s.remoteAction(confirmed) }
        XCTAssertFalse(s.processes.isEmpty)
        try await wait { s.processes.isEmpty }
        XCTAssertTrue(FileManager.default.fileExists(atPath:marker.path))
        XCTAssertEqual(s.data.history.first?.failed,false)
    }
    func testChangedFileAsksAgainInsteadOfRunning() throws {
        let marker = root.appendingPathComponent("ran"), url = try script("edit.sh")
        let s = store()
        s.addFiles([url],toPad:true)
        let tool = try XCTUnwrap(s.data.pinned.first)
        XCTAssertTrue(s.approve(tool,try tool.files.map(Script.read)))
        _ = try script("edit.sh","touch '\(marker.path)'")
        s.changed.insert(tool.id)
        s.openRemote = {}
        s.from(.pad) { s.remoteAction(tool) }
        guard case .review? = s.sheet else { return XCTFail("Expected another check") }
        XCTAssertTrue(s.processes.isEmpty)
    }
    private func window<V:View>(_ view:V,_ s:Store) -> NSWindow {
        let w = NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:500,height:500),styleMask:[.titled],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView:view.environmentObject(s)); w.orderBack(nil)
        return w
    }
    func testShortStepsStayOnThePadAndLongOnesOpenTheLibrary() async throws {
        let s = store()
        s.addFiles([try script("one.command")],toPad:true)
        var pads = 0, libraries = 0
        s.openRemote = { pads += 1 }; s.reopen = { libraries += 1 }
        let library = window(Home(),s); defer { library.close() }
        let tool = s.data.pinned[0]
        s.from(.pad) { s.remoteAction(tool) }
        XCTAssertEqual(s.host,.pad); XCTAssertEqual(pads,1); XCTAssertEqual(libraries,0)
        s.from(.pad) { s.present(.key(tool)) }
        XCTAssertEqual(s.host,.pad); XCTAssertEqual(libraries,0)
        try await Task.sleep(nanoseconds:200_000_000)
        XCTAssertNil(library.attachedSheet)
        // “更多设置” is pressed inside the pad panel. The full editor belongs to the library.
        s.present(.edit(tool))
        XCTAssertEqual(s.host,.library); XCTAssertEqual(libraries,1)
        try await wait { library.attachedSheet != nil }
        s.sheet = nil
        try await wait { library.attachedSheet == nil }
    }
    func testKeyLookKeepsConfirmationAndIgnoresStaleFields() throws {
        let s = store()
        s.addFiles([try script("look.command")],toPad:true)
        var draft = s.data.pinned[0]
        XCTAssertTrue(s.approve(draft,try draft.files.map(Script.read)))
        let approved = s.data.pinned[0].approved
        draft.keyTitle = "  短名 "; draft.keySymbol = "bolt"; draft.keyColor = 2; draft.title = "旧稿"
        s.restyle(draft)
        let now = s.data.pinned[0]
        XCTAssertEqual(now.keyTitle,"短名"); XCTAssertEqual(now.keySymbol,"bolt"); XCTAssertEqual(now.keyColor,2)
        XCTAssertNotEqual(now.title,"旧稿"); XCTAssertEqual(now.approved,approved); XCTAssertFalse(approved.isEmpty)
        draft.keyTitle = " "; s.restyle(draft)
        XCTAssertNil(s.data.pinned[0].keyTitle)
    }
    func testServiceThatIsItsOwnProcessCanBeStopped() async throws {
        let s = store()
        s.addFiles([try script("启动预览.sh","sleep 30"),try script("停止预览.sh","sleep 1")],toPad:true)
        s.data.items[0].mode = .managed; s.data.items[0].port = 9
        let tool = s.data.items[0]
        XCTAssertTrue(s.approve(tool,try tool.files.map(Script.read)))
        let item = s.data.items[0]
        s.perform(item)
        let child = try XCTUnwrap(s.processes[item.id]); defer { if child.isRunning { child.terminate() } }
        XCTAssertEqual(s.control(item),.wait)
        s.online = [item.id]
        XCTAssertEqual(s.control(item),.interrupt)
        // While its stop script runs there is nothing to press.
        s.halting = [item.id]
        XCTAssertEqual(s.control(item),.wait)
        s.interrupt(item)
        try await wait { s.processes.isEmpty }
        XCTAssertTrue(s.halting.isEmpty); XCTAssertTrue(s.interrupted.isEmpty)
        XCTAssertEqual(s.data.history.first?.result,"已取消"); XCTAssertEqual(s.data.history.first?.failed,false)
    }
    func testOpeningDetailsClosesThePad() throws {
        let s = store(); var steps = [String]()
        s.reopen = { steps.append("library") }; s.closeRemote = { steps.append("close") }
        s.show(search:true)
        XCTAssertEqual(steps,["library","close"]); XCTAssertTrue(s.wantsSearch)
    }
    func testPadHangsBelowItsIconAndStaysOnScreen() {
        let visible = CGRect(x:0,y:60,width:1440,height:810), size = CGSize(width:360,height:400)
        let normal = PadPlace.frame(size,icon:CGRect(x:900,y:870,width:28,height:30),visible:visible)
        XCTAssertEqual(normal.maxY,870-PadPlace.gap); XCTAssertEqual(normal.minX,900)
        let edge = PadPlace.frame(size,icon:CGRect(x:1400,y:870,width:28,height:30),visible:visible)
        XCTAssertEqual(edge.maxX,1440-PadPlace.gap)
        let hidden = PadPlace.frame(size,icon:nil,visible:visible)
        XCTAssertEqual(hidden.maxX,1440-PadPlace.gap); XCTAssertEqual(hidden.maxY,870-PadPlace.gap)
        let tall = PadPlace.frame(CGSize(width:360,height:2000),icon:nil,visible:visible)
        XCTAssertGreaterThanOrEqual(tall.minY,visible.minY)
        let second = PadPlace.frame(size,icon:CGRect(x:-300,y:870,width:28,height:30),visible:CGRect(x:-1440,y:0,width:1440,height:870))
        XCTAssertEqual(second.maxX,-PadPlace.gap)
    }
    func testDropAcceptsScriptsFoldersAndApps() throws {
        let s = store()
        let folder = root.appendingPathComponent("Notes"); try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        s.addFiles([try script("a.command"),folder,URL(fileURLWithPath:"/System/Applications/TextEdit.app")],toPad:true)
        XCTAssertEqual(Set(s.data.pinned.map(\.kind)),[.script,.document,.application])
        XCTAssertTrue(s.data.items.allSatisfy { $0.approved.isEmpty })
    }
    func testPairWithoutPortOffersBothButtons() throws {
        let s = store()
        s.addFiles([try script("启动模型.command"),try script("停止模型.command")],toPad:true)
        let tool = try XCTUnwrap(s.data.pinned.first)
        XCTAssertNotNil(tool.stopPath)
        XCTAssertFalse(s.offersBoth(tool))
        XCTAssertTrue(s.approve(tool,try tool.files.map(Script.read)))
        XCTAssertTrue(s.offersBoth(try XCTUnwrap(s.data.pinned.first)))
    }

    // MARK: Origins

    private struct Fake: ChatRecords {
        let name = "Codex", isPresent = true
        var title = "做周报"
        func traces(_ subjects: [Subject], stop: @Sendable () -> Bool) -> [String:[Trace]] {
            Dictionary(uniqueKeysWithValues:subjects.filter { $0.name.hasPrefix("known") }.map {
                ($0.path,[Trace(past:Background(source:name,thread:"00000000-0000-4000-8000-000000000001",title:title,told:"双击它生成周报",date:$0.born,evidence:.created),score:100)])
            })
        }
    }
    private func tracing() -> Store { Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false,tracer:Tracer(records:[Fake()])) }

    func testConversationsAreReadOnlyAfterTheUserAgrees() async throws {
        let s = tracing()
        s.addFiles([try script("known.command"),try script("other.command")])
        s.trace(); XCTAssertNil(s.traceTask); XCTAssertTrue(s.data.items.allSatisfy { $0.background == nil })
        XCTAssertEqual(s.traceable,2)
        s.allowTracing()
        try await wait { s.traceTask == nil && s.untraced.isEmpty }
        let known = try XCTUnwrap(s.data.items.first { $0.path.hasSuffix("known.command") }), other = try XCTUnwrap(s.data.items.first { $0.path.hasSuffix("other.command") })
        XCTAssertEqual(s.about(known),"双击它生成周报")
        XCTAssertEqual(other.background?[other.path]?.evidence,Background.Evidence.none)
        XCTAssertTrue(s.data.items.allSatisfy { $0.approved.isEmpty && !$0.favorite }); XCTAssertTrue(s.data.history.isEmpty)
        XCTAssertEqual(try Library(folder:root.appendingPathComponent("Library")).load().readChats,true)
        s.forbidTracing()
        XCTAssertTrue(s.data.items.allSatisfy { $0.background == nil }); XCTAssertEqual(s.traceable,0)
        s.trace(); XCTAssertNil(s.traceTask)
    }
    func testTurningItOffDuringASearchKeepsNothing() async throws {
        let s = tracing()
        s.addFiles([try script("known.command")])
        s.allowTracing(); let task = s.traceTask; s.forbidTracing()
        await task?.value
        XCTAssertNil(s.data.items[0].background); XCTAssertEqual(s.data.readChats,false)
    }
    func testOpenEditorDoesNotEraseAFinishedSearch() async throws {
        let s = tracing()
        s.addFiles([try script("known.command")])
        var draft = s.data.items[0]; draft.title = "新名字"
        s.allowTracing(); try await wait { s.traceTask == nil }
        s.edit(draft)
        XCTAssertEqual(s.data.items[0].title,"新名字"); XCTAssertEqual(s.data.items[0].background?[draft.path]?.title,"做周报")
        // The user's own note is always shown first.
        s.data.items[0].note = "我的说明"; XCTAssertEqual(s.about(s.data.items[0]),"我的说明")
    }

    /// The full list shows what runs first, then one group per category, and moves on when a tool stops.
    func testFullListIsGroupedAndRunningToolsComeFirst() throws {
        let s = store()
        s.addFiles([try script("a.command"),try script("b.command"),try script("c.command")])
        for (i,group) in ["开发工具","AI 服务","AI 服务"].enumerated() { s.data.items[i].category = group; s.data.items[i].title = ["a","b","c"][i] }
        XCTAssertTrue(s.isGrouped); XCTAssertEqual(s.visible.map(\.title),["b","c","a"])
        XCTAssertEqual(s.grouped(s.visible).map { $0.1.count },[2,1])
        s.online = [s.data.items[0].id]
        XCTAssertEqual(s.visible.map(\.title),["a","b","c"]); XCTAssertEqual(s.grouped(s.visible).first?.0,L("正在运行"))
        s.online = []; XCTAssertEqual(s.visible.map(\.title),["b","c","a"])
        s.query = "a"; XCTAssertFalse(s.isGrouped); s.query = ""
        s.order = .name; XCTAssertFalse(s.isGrouped); XCTAssertEqual(s.visible.map(\.title),["a","b","c"])
    }

    /// Shared answers must follow every change, including going from nothing to something and back.
    func testSharedAnswersFollowChanges() throws {
        let s = store()
        XCTAssertNil(s.tip); XCTAssertEqual(s.count(.all),0); XCTAssertTrue(s.visible.isEmpty)
        s.addFiles([try script("a.command"),try script("zebra.command","claude")])
        XCTAssertEqual(s.count(.all),2); XCTAssertEqual(s.count(.stars),0); XCTAssertEqual(s.count(.pending),2)
        s.facts = ToolFacts.collect(s.data.items)
        XCTAssertEqual(s.tip,.fillPad(2))
        s.toggle(s.data.items[0])
        XCTAssertEqual(s.count(.stars),1); XCTAssertNotEqual(s.tip,.fillPad(2))
        s.query = "zebra"; XCTAssertEqual(s.visible.map(\.title),["zebra"])
        s.query = ""; XCTAssertEqual(s.visible.count,2)
        let item = s.data.items[1]
        s.log(HubCore.Record(tool:item,action:.start,result:"执行成功")); XCTAssertEqual(s.live(item),.success)
        s.log(HubCore.Record(tool:item,action:.start,result:"退出码 1",failed:true)); XCTAssertEqual(s.live(item),.failure)
        s.online = [item.id]; XCTAssertEqual(s.count(.running),1)
        s.online = []; XCTAssertEqual(s.count(.running),0)
        let flow = Tool.workflow("f",steps:[item.id],category:"x"); XCTAssertFalse(s.isStep(item.id))
        s.data.items.append(flow); XCTAssertTrue(s.isStep(item.id))
    }
    func testStatusGoesAway() async throws {
        let s = store()
        s.addFiles([try script("a.command")]); XCTAssertFalse(s.status.isEmpty)
        try await wait { s.status.isEmpty }
    }

    // MARK: New tools, failures, search and requests from outside

    /// A store that works like the real one, pointed at this test's folders only.
    private func live() -> Store {
        let folder = root.appendingPathComponent("Library")
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let library = Library(folder:folder); var empty = Catalog(); empty.monitor = false; try? library.save(empty)
        return Store(library:library,tracer:Tracer(records:[]),watchHome:root.appendingPathComponent("tools").path)
    }
    func testNewFileIsAnnouncedThenConfirmingGivesItAKeyWithoutRunning() async throws {
        let marker = root.appendingPathComponent("ran"), s = store()
        var badge = [Bool](); s.badge = { badge.append($0) }
        let url = try script("made.command","touch '\(marker.path)'")
        let real = Store(library:s.library,refreshEnabled:false,watchHome:root.appendingPathComponent("tools").path)
        real.badge = { badge.append($0) }
        real.arrived([url.path])
        try await wait { !real.data.arrived.isEmpty }
        let tool = try XCTUnwrap(real.data.arrived.first)
        XCTAssertTrue(tool.approved.isEmpty); XCTAssertFalse(tool.favorite); XCTAssertEqual(badge.last,true)
        real.from(.pad) { real.greet(tool) }
        guard case .review(let shown,let files)? = real.sheet else { return XCTFail("Expected first look") }
        XCTAssertTrue(real.approve(shown,files))
        XCTAssertEqual(real.data.pinned.map(\.id),[tool.id]); XCTAssertTrue(real.data.arrived.isEmpty); XCTAssertEqual(badge.last,false)
        XCTAssertFalse(FileManager.default.fileExists(atPath:marker.path)); XCTAssertTrue(real.data.history.isEmpty)
        // The same file reported again is old news.
        real.arrived([url.path]); XCTAssertEqual(real.data.items.count,1)
    }
    func testDismissedArrivalStaysInTheListUnconfirmed() async throws {
        let s = Store(library:Library(folder:root.appendingPathComponent("Library")),refreshEnabled:false,watchHome:root.appendingPathComponent("tools").path)
        s.arrived([try script("later.command").path])
        try await wait { !s.data.arrived.isEmpty }
        s.dismissArrival(s.data.arrived[0])
        XCTAssertTrue(s.data.arrived.isEmpty); XCTAssertEqual(s.data.items.count,1); XCTAssertTrue(s.data.items[0].approved.isEmpty); XCTAssertTrue(s.data.pinned.isEmpty)
    }
    func testNothingRepeatsWhileIdleAndFollowingEndsByItself() async throws {
        let s = live()
        try await wait { s.checkedAt != nil }
        XCTAssertFalse(s.isFollowing)
        let first = s.checkedAt
        try await Task.sleep(nanoseconds:6_000_000_000)
        XCTAssertEqual(s.checkedAt,first)
        s.look(); try await wait { s.checkedAt != first }
        XCTAssertFalse(s.isFollowing)
    }
    func testFailureOffersHelpAndHidesSecrets() async throws {
        let url = try script("sync.sh","echo 'API_KEY=supersecret99'; echo 'disk missing' >&2; exit 3"), s = store()
        s.addFiles([url],toPad:true)
        let tool = try XCTUnwrap(s.data.pinned.first)
        var managed = tool; managed.mode = .managed; s.data.items[0] = managed
        XCTAssertTrue(s.approve(managed,try managed.files.map(Script.read)))
        s.perform(s.data.items[0])
        try await wait { s.trouble != nil }
        let record = try XCTUnwrap(s.trouble), text = Handoff.text(s.data.items[0],record)
        XCTAssertFalse(text.contains(url.path))
        XCTAssertTrue(text.contains(url.lastPathComponent))
        XCTAssertTrue(text.contains("disk missing"))
        XCTAssertFalse(text.contains("supersecret99"))
        var demo = s.data.items[0]
        demo.path = "/example/desktop/sync.sh"
        demo.note = "purpose api_key=shouldNeverLeave"
        XCTAssertFalse(Handoff.text(demo,record).contains("purpose"))
        let expanded = Handoff.text(demo,record,includePath:true,includeContext:true)
        XCTAssertTrue(expanded.contains(demo.path))
        XCTAssertTrue(expanded.contains("purpose"))
        XCTAssertFalse(expanded.contains("shouldNeverLeave"))
        s.from(.pad) { s.askForHelp(record) }
        guard case .fix? = s.sheet else { return XCTFail("Expected prepared text") }
        try Data("#!/bin/bash\necho fine\n".utf8).write(to:url)
        s.data.items[0].approved = [:]
        XCTAssertTrue(s.approve(s.data.items[0],try s.data.items[0].files.map(Script.read)))
        s.perform(s.data.items[0])
        try await wait { s.data.history.first?.failed == false }
        XCTAssertNil(s.trouble)
    }
    func testRequestsFromOutsideObeyTheSameRules() async throws {
        let marker = root.appendingPathComponent("ran"), s = store()
        s.addFiles([try script("act.sh","touch '\(marker.path)'")],toPad:true)
        var tool = s.data.items[0]; tool.mode = .managed; s.data.items[0] = tool
        XCTAssertEqual(s.request(UUID()),.missing)
        XCTAssertEqual(s.request(tool.id),.unconfirmed)
        guard case .review? = s.sheet else { return XCTFail("Expected first look") }
        try await Task.sleep(nanoseconds:300_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath:marker.path))
        XCTAssertTrue(s.approve(tool,try tool.files.map(Script.read)))
        XCTAssertEqual(s.request(tool.id),.started(tool.title))
        try await wait { FileManager.default.fileExists(atPath:marker.path) && s.data.history.first?.result == "执行成功" }
    }
    func testSearchPrefersExactWordsThenReadsTheSentence() throws {
        let s = store()
        s.data.items = [Tool(path:"/x/a.command",title:"票据归档",category:"其他"),Tool(path:"/x/b.command",title:"资料同步",category:"其他")]
        XCTAssertNil(s.padSearch("同步").hint); XCTAssertEqual(s.padSearch("同步").items.map(\.title),["资料同步"])
        let said = s.padSearch("帮我整理发票的那个")
        XCTAssertEqual(said.items.first?.title,"票据归档"); XCTAssertNotNil(said.hint)
        s.query = "帮我整理发票的那个"; XCTAssertEqual(s.visible.first?.title,"票据归档")
    }
}

extension FlowTests {
    func testChangingWorkspaceKeepsServicesAndSurvivesRelaunch() throws {
        let s = store()
        let a = Tool(path:try script("a.command").path,category:"One")
        let b = Tool(path:try script("b.command").path,category:"Two")
        s.data.items = [a,b]; s.data.pin([b.id])
        s.online = [b.id]
        try s.data.updateSpace(id:nil,name:"Office",members:[a.id])
        let id = try XCTUnwrap(s.data.activeSpace)
        s.switchSpace(nil)
        XCTAssertEqual(s.scope,.stars)
        XCTAssertEqual(s.data.pinned.map(\.id),[b.id])
        s.switchSpace(id)
        XCTAssertEqual(s.online,[b.id])
        XCTAssertEqual(store().data.pinned.map(\.id),[a.id])
        XCTAssertEqual(s.spaceName,"Office")
    }
    func testFailurePreservesWorkspaceAndBindings() throws {
        let s = store()
        var next = s.data
        try next.updateSpace(id:nil,name:"Review",members:[])
        XCTAssertFalse(s.commitSpaces(next,persist:{ false }))
        XCTAssertTrue(s.data.spaces.isEmpty)
        XCTAssertNil(s.data.activeSpace)
    }
    func testOpeningKitOnlyPreviewsThenWorkflowRequiresEachReview() async throws {
        let s = store()
        let a = Tool(path:try script("one.command","open one.txt").path,category:"Office")
        let b = Tool(path:try script("two.command","open two.txt").path,category:"Office")
        let flow = Tool.workflow("Morning",steps:[a.id,b.id],category:"Office")
        var sender = Catalog()
        sender.items = [a,b,flow]
        let url = root.appendingPathComponent("Example.taprowkit")
        try ToolKit(catalog:sender,selection:[flow.id],name:"Example").write(to:url)
        s.previewKit(url)
        try await wait { !s.loadingKit }
        guard case .importKit(let kit) = s.sheet else { return XCTFail("No preview") }
        XCTAssertTrue(s.data.items.isEmpty)
        XCTAssertTrue(s.data.history.isEmpty)
        _ = try kit.installing(into:s.data,in:root,bindings:["key-2.target":a.path,"key-3.target":b.path],spaceName:"Example",useScripts:false) { draft in
            XCTAssertTrue(s.commitSpaces(draft))
        }
        let imported = try XCTUnwrap(s.data.pinned.first)
        XCTAssertEqual(s.data.pinned.count,1)
        for step in try s.data.plan(for:imported) {
            XCTAssertThrowsError(try s.data.reviewToken(for:imported))
            XCTAssertTrue(s.approve(step,try step.files.map(Script.read)))
        }
        let token = try s.data.reviewToken(for:imported)
        XCTAssertTrue(s.acceptTarget(imported,token:token))
        XCTAssertTrue(s.data.history.isEmpty)
        XCTAssertTrue(s.processes.isEmpty)
    }
}
