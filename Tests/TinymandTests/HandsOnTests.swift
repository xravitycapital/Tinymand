import XCTest
import SwiftUI
@testable import HubCore
@testable import TapRow

@MainActor final class HandsOnTests:XCTestCase {
    var temp:URL!
    override func setUp() async throws {
        _ = NSApplication.shared
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("Tinymand-E2E-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
    }
    override func tearDown() async throws { try FileManager.default.removeItem(at:temp) }
    func box(_ label:String) -> Store { Store(library:Library(folder:temp.appendingPathComponent(label)), refreshEnabled:false, tracer:Tracer(records:[])) }
    func tool(_ name:String, code:String = "echo sample", reviewed:Bool = true) throws -> Tool {
        let url = temp.appendingPathComponent(name+".command")
        try Data(("#!/bin/sh\n"+code+"\n").utf8).write(to:url)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        var t = Tool(path:url.path,title:name,category:"demo",mode:.managed)
        if reviewed { t.approved[t.path] = try Script.read(t.path).digest }
        return t
    }
    func settle(_ predicate:@escaping ()->Bool) async throws {
        let timeout=Date().addingTimeInterval(8)
        while !predicate() && Date()<timeout { try await Task.sleep(nanoseconds:25_000_000) }
        let done = predicate(); XCTAssertTrue(done)
    }
    func testLiveProcessSwitchReorderRenameDeleteAndRelaunch() async throws {
        let s = box("Desk")
        let a = try tool("Short job",code:"/bin/sleep 1.5\necho finished")
        let b = try tool("Plan"), c = try tool("Teaching")
        s.data.items=[a,b,c]; s.data.pin([a.id,b.id])
        var draft = s.data
        try draft.updateSpace(id:nil,name:"Writing",members:[c.id,a.id])
        let id = try XCTUnwrap(draft.activeSpace)
        try draft.updateSpace(id:nil,name:"Teaching",members:[b.id,c.id])
        XCTAssertTrue(s.commitSpaces(draft))
        s.switchSpace(nil); s.from(.pad){ s.remoteAction(a) }
        try await settle { s.processes[a.id]?.isRunning == true }
        let pid = try XCTUnwrap(s.processes[a.id]?.processIdentifier)
        s.switchSpace(id)
        XCTAssertEqual(s.data.pinned.map(\.id),[c.id,a.id])
        XCTAssertEqual(s.processes[a.id]?.processIdentifier,pid)
        draft = s.data
        try draft.updateSpace(id:id,name:"Notes",members:[a.id,c.id])
        XCTAssertTrue(s.commitSpaces(draft))
        let reloaded = box("Desk")
        XCTAssertEqual(reloaded.data.currentSpace?.name,"Notes")
        XCTAssertEqual(reloaded.data.pinned.map(\.id),[a.id,c.id])
        draft = s.data; draft.deleteSpace(id)
        XCTAssertTrue(s.commitSpaces(draft))
        XCTAssertEqual(s.processes[a.id]?.processIdentifier,pid)
        XCTAssertTrue(s.processes[a.id]?.isRunning == true)
        XCTAssertEqual(s.data.pinned.map(\.id),[a.id,b.id])
        XCTAssertEqual(s.data.spaces.count,1)
        XCTAssertEqual(s.data.items.count,3)
        try await settle { s.processes.isEmpty && !s.data.history.isEmpty }
        XCTAssertEqual(s.data.history.first?.failed,false)
        XCTAssertTrue(FileManager.default.fileExists(atPath:c.path))
        XCTAssertEqual(box("Desk").data.items.first?.approved,a.approved)
    }
    func testSenderAndRecipientNoSourceThenUseLocalBinding() async throws {
        let sender = box("Writer")
        var a = try tool("Report",code:"echo only-on-sender")
        a.note = "not-shared"; a.link(Conversation(title:"not-a-shared-thread"),to:a.path)
        sender.data.items=[a];sender.data.pin([a.id])
        let url=temp.appendingPathComponent("Plain.tinymandkit")
        try ToolKit(catalog:sender.data,selection:sender.data.pinned.map(\.id),name:"Daily").write(to:url)
        let payload = try String(contentsOf:url,encoding:.utf8)
        for forbidden in ["not-shared","not-a-shared-thread",temp.path,"only-on-sender",a.id.uuidString,"approved","history"] { XCTAssertFalse(payload.contains(forbidden)) }
        let receiver=box("Reader")
        receiver.previewKit(url)
        try await settle { !receiver.loadingKit }
        guard case .importKit(let kit) = receiver.sheet else { return XCTFail("No preview") }
        XCTAssertEqual(kit.needsFiles.count,1);XCTAssertTrue(kit.scripts.isEmpty)
        XCTAssertTrue(receiver.data.items.isEmpty)
        XCTAssertThrowsError(try kit.installing(into:receiver.data,in:temp,bindings:[:],spaceName:"Daily",useScripts:false){ _ in XCTFail() })
        let local = try tool("LocalCopy",code:"echo receiver")
        _ = try kit.installing(into:receiver.data,in:temp,bindings:["key-1.target":local.path],spaceName:"Daily",useScripts:false){ d in XCTAssertTrue(receiver.commitSpaces(d)) }
        let after=box("Reader")
        XCTAssertEqual(after.data.currentSpace?.name,"Daily");XCTAssertEqual(after.data.pinned.first?.path,local.path)
        XCTAssertTrue(after.data.pinned.first!.approved.isEmpty);XCTAssertTrue(after.data.history.isEmpty)
    }
    func testAttachedImportFirstReviewRunAndExportAgain() async throws {
        let a=try tool("Demo",code:"echo ran-once")
        let sender=box("One"); sender.data.items=[a]; sender.data.pin([a.id])
        let url=temp.appendingPathComponent("Demo.tinymandkit")
        try ToolKit(catalog:sender.data,selection:[a.id],name:"Demo",include:[a.id]).write(to:url)
        let receiver=box("Two"); receiver.previewKit(url)
        try await settle { !receiver.loadingKit }
        guard case .importKit(let kit) = receiver.sheet else {return XCTFail("Missing preview")}
        let files=receiver.library.folder.appendingPathComponent("Toolkits")
        XCTAssertFalse(FileManager.default.fileExists(atPath:files.path))
        receiver.sheet=nil
        _ = try kit.installing(into:receiver.data,in:files,bindings:[:],spaceName:"Demo",useScripts:true){ draft in XCTAssertTrue(receiver.commitSpaces(draft)) }
        let copy = try XCTUnwrap(receiver.data.pinned.first)
        XCTAssertNotEqual(copy.path,a.path)
        XCTAssertFalse(receiver.data.history.count>0);XCTAssertTrue(receiver.processes.isEmpty)
        receiver.from(.pad) { receiver.remoteAction(copy) }
        guard case .review(_,let scripts) = receiver.sheet else {return XCTFail("Review required")}
        XCTAssertTrue(receiver.approve(copy,scripts))
        XCTAssertTrue(receiver.data.history.isEmpty && receiver.processes.isEmpty)
        receiver.sheet=nil
        receiver.from(.pad){receiver.remoteAction(receiver.data.pinned[0])}
        try await settle { receiver.processes.isEmpty && receiver.data.history.count == 1 }
        XCTAssertEqual(receiver.data.history[0].failed,false)
        XCTAssertTrue(receiver.data.history[0].output.contains("ran-once"))
        let again=try ToolKit(catalog:receiver.data,selection:[copy.id],name:"Again")
        XCTAssertTrue(again.scripts.isEmpty);XCTAssertTrue(sender.data.history.isEmpty)
    }
    func testShippedBilingualExampleThenDeleteOnlyTheWorkspace() async throws {
        let folder=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples")
        for lang in ["zh-Hans","en"] {
            let s = box(lang);let url=folder.appendingPathComponent("Writing-"+lang+".tinymandkit")
            s.previewKit(url)
            try await settle { !s.loadingKit }
            guard case .importKit(let kit) = s.sheet else { return XCTFail("No preview") }
            XCTAssertEqual(kit.scripts.count,3)
            XCTAssertTrue(s.data.items.isEmpty)
            let files=s.library.folder.appendingPathComponent("Toolkits")
            _ = try kit.installing(into:s.data,in:files,bindings:[:],spaceName:kit.name,useScripts:true){ draft in XCTAssertTrue(s.commitSpaces(draft)) }
            XCTAssertTrue(s.data.pinned.allSatisfy { $0.approved.isEmpty })
            XCTAssertEqual(s.data.pinned.map(\.title),kit.layout.keys.map(\.title))
            XCTAssertTrue(s.data.history.isEmpty && s.processes.isEmpty)
            var next=s.data; next.deleteSpace(try XCTUnwrap(next.activeSpace))
            XCTAssertTrue(s.commitSpaces(next))
            let check=box(lang)
            XCTAssertTrue(check.data.spaces.isEmpty && check.data.pinned.isEmpty)
            XCTAssertEqual(check.data.items.count,3)
            XCTAssertTrue(check.data.items.allSatisfy{FileManager.default.fileExists(atPath:$0.path)})
        }
    }
}

extension HandsOnTests {
    func testFavoritesFollowPadAcrossPagesCustomOrderAndFilters() throws {
        let s = box("Presentation")
        let tools = try ["Zulu","Aqua","Pear","Blue","Gold","Page","Key","Tea","Rose"].map { try tool($0) }
        s.data.items = tools
        s.data.items[2].port = 8888
        let all = tools.map(\.id)
        s.data.pin(all)
        s.navigate(.stars)
        XCTAssertEqual(s.visible.map(\.id),all)
        try s.data.updateSpace(id:nil,name:"Work",members:Array(all.reversed()))
        s.navigate(.stars)
        XCTAssertEqual(s.visible.map(\.id),s.data.pinned.map(\.id))
        XCTAssertEqual(s.visible.map(\.id),Array(all.reversed()))
        s.kind = .service
        XCTAssertEqual(s.visible.map(\.id),[tools[2].id])
        s.kind = .all
        s.order = .name
        XCTAssertEqual(s.visible.first?.title,"Aqua")
        s.order = .normal
        XCTAssertEqual(s.visible.map(\.id),s.data.pinned.map(\.id))
        s.query = "e"
        let subset = s.visible.map(\.id)
        XCTAssertEqual(subset,s.data.pinned.map(\.id).filter(subset.contains))
        s.switchSpace(nil)
        XCTAssertEqual(s.visible.map(\.id),all)
    }
}

extension HandsOnTests {
    func testImportedToolDisplaysBrandedLocationWithoutChangingPaths() {
        let base=Library().folder
        let folder=base.appendingPathComponent("Toolkits/"+UUID().uuidString)
        let url=folder.appendingPathComponent("key-1.target.command")
        let location=compactPath(url.path)
        XCTAssertFalse(location.lowercased().contains("taprow"))
        XCTAssertTrue(location.hasSuffix("key-1.target.command"))
        XCTAssertFalse(compactPath(folder.path).lowercased().contains("taprow"))
        XCTAssertEqual(compactPath("/tmp/a.command"),"/tmp/a.command")
    }
}

extension HandsOnTests {
    func testOldReviewButtonCannotLaunchNewlyApprovedTool() async throws {
        let s = box("Review")
        let original = try tool("Unreviewed", reviewed:false)
        s.data.items = [original]; s.data.pin([original.id]); s.navigate(.stars)
        XCTAssertTrue(s.pending(try XCTUnwrap(s.currentRecord(original.id))))
        XCTAssertTrue(s.approve(original,try original.files.map(Script.read)))
        let fresh = try XCTUnwrap(s.currentRecord(original.id))
        XCTAssertFalse(s.pending(fresh))
        XCTAssertEqual(s.actionTitle(fresh),fresh.runTitle)
        for surface in [Store.Host.library,Store.Host.pad] {
            s.from(surface) { s.pressShown(original,intent:.run,reviewOnly:true,pad:surface == .pad) }
            guard case .review = s.sheet else { return XCTFail("Review should only open the review sheet") }
            XCTAssertTrue(s.processes.isEmpty && s.data.history.isEmpty)
            s.sheet = nil
        }
        s.pressShown(fresh,intent:.run,reviewOnly:false)
        try await settle { s.processes.isEmpty && s.data.history.count == 1 }
        XCTAssertEqual(s.data.history[0].failed,false)
    }

    func testExpiredRunAndStopDoNotChangeIntent() throws {
        let s = box("Controls")
        let initial=try tool("Print")
        s.data.items=[initial]
        s.pressShown(initial,intent:.stop,reviewOnly:false)
        XCTAssertTrue(s.processes.isEmpty && s.data.history.isEmpty)
        var another=initial
        another.path=try tool("Other").path
        s.data.items=[another]
        s.pressShown(initial,intent:.run,reviewOnly:false)
        XCTAssertTrue(s.processes.isEmpty && s.sheet == nil)
        s.data.items=[]
        XCTAssertNil(s.currentRecord(initial.id))
        s.pressShown(initial,intent:.run,reviewOnly:true)
        XCTAssertTrue(s.processes.isEmpty && s.sheet == nil && s.data.history.isEmpty)
    }

    func testSpaceNameValidationMatchesCommit() throws {
        var data = Catalog()
        try data.updateSpace(id:nil,name:"Training",members:[])
        XCTAssertNil(data.workspaceNameError("Training",except:data.activeSpace))
        for invalid in ["", "  ", "Default", "默认空间","Training", " training  ","a\nb",String(repeating:"x",count:31)] {
            XCTAssertNotNil(data.workspaceNameError(invalid))
            XCTAssertThrowsError(try data.updateSpace(id:nil,name:invalid,members:[]))
        }
        XCTAssertNil(data.workspaceNameError("Teaching"))
    }
}

extension HandsOnTests {
    func testImportedSourcesAreClearLocalAndSurviveRelaunch() throws {
        let writer = box("Publisher")
        let a = try tool("My task")
        writer.data.items=[a]
        let kit=try ToolKit(catalog:writer.data,selection:[a.id],name:"My bundle",include:[a.id])
        let reader=box("Recipient")
        let files=reader.library.folder.appendingPathComponent("Toolkits")
        let draft=try kit.installing(into:reader.data,in:files,bindings:[:],spaceName:"Desk",useScripts:true){ _ in }
        XCTAssertTrue(reader.commitSpaces(draft))
        let reopened=box("Recipient")
        var copy=try XCTUnwrap(reopened.data.pinned.first)
        XCTAssertEqual(copy.importedKitName,"My bundle")
        XCTAssertTrue(reopened.about(copy).contains("My bundle"))
        XCTAssertFalse(reopened.about(copy).contains("Toolkits /"))
        let again=try ToolKit(catalog:reopened.data,selection:[copy.id],name:"Team")
        let encoded=String(decoding:try JSONEncoder().encode(again),as:UTF8.self)
        XCTAssertFalse(encoded.contains("My bundle"))
        XCTAssertFalse(encoded.contains("importedKitName"))
        copy.importedKitName=nil
        XCTAssertTrue(reopened.about(copy).contains("Desk"))
        XCTAssertFalse(reopened.about(copy).contains("Toolkits /"))
        let userFiles=try kit.installing(into:Catalog(),in:files,bindings:["key-1.target":a.path],spaceName:"Local",useScripts:false){ _ in }
        XCTAssertNil(userFiles.pinned.first?.importedKitName)
    }
}

extension HandsOnTests {
    func testHighlightedRowAndDetailsStayInSyncThroughNavigationImportAndApproval() throws {
        let s=box("Selection")
        let a=try tool("UniqueSearchTarget",reviewed:false), b=try tool("B",reviewed:false), c=try tool("C",reviewed:false)
        s.data.items=[a,b,c];s.data.pin([c.id,b.id])
        func check(_ id:UUID, pending:Bool = true, line:UInt = #line) throws {
            let rows=s.visible.filter { s.rowIsSelected($0.id) }
            XCTAssertEqual(rows.map(\.id),[id],line:line)
            let detail=try XCTUnwrap(s.current, line:line)
            let item=try XCTUnwrap(s.currentRecord(id),line:line)
            XCTAssertEqual(item,detail,line:line)
            XCTAssertEqual(rows.first,detail,line:line)
            XCTAssertEqual(s.shouldReview(item,intent:s.control(item)),pending,line:line)
            XCTAssertEqual(s.actionTitle(item),pending ? detail.reviewTitle : detail.runTitle,line:line)
        }
        s.navigate(.stars);try check(c.id)
        s.selected=b.id;try check(b.id)
        s.pressShown(b,intent:.run,reviewOnly:true)
        XCTAssertEqual(s.scope,.stars)
        try check(b.id)
        XCTAssertTrue(s.data.history.isEmpty)
        s.sheet = nil
        s.moveSelection(by:1);try check(b.id)
        s.moveSelection(by:-1);try check(c.id)
        s.navigate(.all);s.selected=a.id;try check(a.id)
        var d=s.data
        try d.updateSpace(id:nil,name:"Samples",members:[b.id,a.id])
        XCTAssertTrue(s.commitSpaces(d))
        s.navigate(.stars);try check(b.id)
        s.moveSelection(by:1);try check(a.id)
        XCTAssertTrue(s.approve(a,try a.files.map(Script.read)))
        try check(a.id,pending:false)
        s.switchSpace(nil);try check(c.id)
        s.switchSpace(d.activeSpace);try check(b.id)
        s.query="UniqueSearchTarget"
        try check(a.id,pending:false)
        s.query="nothing-matches"
        XCTAssertNil(s.current)
        XCTAssertFalse(s.data.items.contains{ s.rowIsSelected($0.id) })
        s.navigate(.stars)
        var sender=Catalog();let incoming=try tool("Added")
        sender.items=[incoming]
        let kit=try ToolKit(catalog:sender,selection:[incoming.id],name:"Team",include:[incoming.id])
        _=try kit.installing(into:s.data,in:s.library.folder.appendingPathComponent("Toolkits"),bindings:[:],spaceName:"Team",useScripts:true){ draft in XCTAssertTrue(s.commitSpaces(draft)) }
        s.navigate(.stars)
        try check(try XCTUnwrap(s.data.pinned.first).id)
        XCTAssertTrue(s.data.history.isEmpty)
    }

    func testSameNameDifferentPackagesAndLegacyOriginsAreDistinguishable() throws {
        let s=box("Labels")
        let name="Research reports and clips"
        let root=s.library.folder.appendingPathComponent("Toolkits")
        for (i,text) in ["One","Two","Three"].enumerated() {
            var sender=Catalog()
            var t=try tool("Source-\(i)",code:"echo \(text)")
            t.title="Daily"
            sender.items=[t]
            let kit=try ToolKit(catalog:sender,selection:[t.id],name:name,include:[t.id])
            _=try kit.installing(into:s.data,in:root,bindings:[:],spaceName:"Set \(i)",useScripts:true){ draft in XCTAssertTrue(s.commitSpaces(draft)) }
        }
        s.data.items[2].importedKitName=nil
        let badges=s.data.items.compactMap { s.sourceBadge($0) }
        XCTAssertEqual(Set(badges).count,3)
        XCTAssertTrue(badges[0].hasSuffix(" · 1"))
        XCTAssertTrue(badges[1].hasSuffix(" · 2"))
        XCTAssertEqual(badges[2],"Set 2")
        XCTAssertEqual(Set(s.data.items.map(s.about)).count,3)
        for item in s.data.items { XCTAssertFalse(s.about(item).contains("Toolkits /")) }
    }
}

extension HandsOnTests {
    func testEscOnPadReturnsWithoutApprovalOrExecutionAndDoesNotDismissLibrarySheet() throws {
        let s=box("Cancel")
        let item=try tool("Cancel",reviewed:false)
        s.data.items=[item]
        s.from(.pad){s.review(item)}
        XCTAssertEqual(s.host,.pad)
        XCTAssertTrue(s.dismissPadStep())
        XCTAssertNil(s.sheet)
        XCTAssertFalse(s.dismissPadStep())
        XCTAssertTrue(s.pending(item))
        XCTAssertTrue(s.processes.isEmpty && s.data.history.isEmpty)
        s.present(.exportKit(nil))
        XCTAssertFalse(s.dismissPadStep())
        guard case .exportKit = s.sheet else { return XCTFail("Library sheet was dismissed") }
    }
}
