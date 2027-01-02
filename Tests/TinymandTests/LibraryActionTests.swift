import AppKit
import XCTest
import HubCore
@testable import TapRow

@MainActor final class LibraryActionTests:XCTestCase {
    var root:URL!
    var store:Store!
    let fm=FileManager.default
    override func setUp()async throws {
        _=NSApplication.shared
        root=fm.temporaryDirectory.appendingPathComponent("Tinymand-select-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        store=Store(library:Library(folder:root.appendingPathComponent("catalog")),refreshEnabled:false,tracer:Tracer(records:[]),watchHome:root.path)
        store.data.monitor=false
    }
    override func tearDown()async throws {try fm.removeItem(at:root)}
    func script(_ name:String)throws->Tool {
        let file=root.appendingPathComponent(name+".command")
        try Data("#!/bin/sh\necho sample\n".utf8).write(to:file)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
        var t=Tool(path:file.path,title:name,category:"Samples")
        t.approved[t.path]=try Script.read(t.path).digest
        return t
    }
    func show(_ tools:[Tool])throws->RemovalPlan {
        store.requestRemoval(tools)
        guard case .removal(let plan)=store.sheet else {throw Issue("Expected a review")}
        return plan
    }
    func recycle(_ path:String)throws->URL {
        guard path.hasPrefix(root.path+"/") else {throw Issue("Fixture only")}
        let dst=root.appendingPathComponent("moved-"+UUID().uuidString)
        try fm.moveItem(at:URL(fileURLWithPath:path),to:dst)
        return dst
    }
    func testRangeToggleOrderAndFilterBoundaries()throws {
        let s=store!
        let a=try script("Old A"), b=try script("Old B"), c=try script("Keep")
        s.data.items=[c,b,a];s.query="Old"
        s.pickRow(a.id);s.pickRow(b.id,extend:true)
        XCTAssertEqual(s.selection.ids,[a.id,b.id])
        s.pickRow(a.id);XCTAssertEqual(s.selection.ids,[b.id])
        s.selectAllVisible()
        XCTAssertEqual(s.selectedTools.map(\.id),[a.id,b.id])
        XCTAssertTrue(s.data.history.isEmpty)
        s.query="Keep"
        XCTAssertTrue(s.selectedTools.isEmpty)
        s.selectAllVisible();XCTAssertEqual(s.selectedTools.map(\.id),[c.id])
        s.navigate(.all);XCTAssertFalse(s.selection.editing)
        s.data.markUsed(c,.start);s.toggleUnused()
        XCTAssertEqual(s.visible.map(\.id),[a.id,b.id])
        s.selectAllVisible();s.setPinned(true)
        XCTAssertEqual(s.data.pinned.map(\.id),[a.id,b.id])
        try s.data.updateSpace(id:nil,name:"Team",members:[b.id,c.id])
        s.query="Old";s.selectAllVisible();s.setPinned(false)
        XCTAssertEqual(s.data.pinned.map(\.id),[c.id])
        s.switchSpace(nil);XCTAssertEqual(s.data.pinned.map(\.id),[a.id,b.id])
    }
    func testReviewCancelRemoveRestorePreservesOrderHistoryAndMetadata()throws {
        let s=store!
        let a=try script("A"),b=try script("B"),c=try script("C")
        s.data.items=[a,b,c];s.data.pin([b.id,a.id])
        try s.data.updateSpace(id:nil,name:"One",members:[c.id,a.id,b.id])
        try s.data.updateSpace(id:nil,name:"Two",members:[b.id,c.id])
        s.data.arrivals=[a.id,c.id]
        s.data.markUsed(a,.start);s.data.record(HubCore.Record(tool:a,action:.start,result:"成功"))
        let original=s.data,stale=try show([a,b])
        s.sheet=nil
        XCTAssertThrowsError(try s.applyRemoval(stale,mode:.records))
        XCTAssertEqual(s.data.items.count,3)
        let plan=try show([a,b])
        let result=try s.applyRemoval(plan,mode:.records,trash:{_ in XCTFail();throw Issue("Unexpected move")})
        XCTAssertEqual(result.removed,[a.id,b.id]);XCTAssertTrue(fm.fileExists(atPath:a.path))
        XCTAssertTrue(s.canUndoRemoval);XCTAssertEqual(s.data.arrivals,[c.id])
        XCTAssertTrue(s.data.spaces.allSatisfy{$0.toolIDs==[c.id]})
        XCTAssertTrue(s.data.history.isEmpty);XCTAssertEqual(s.data.insert([a,b]),0)
        s.data.items[0].title="Edited C"
        s.undoRemoval()
        XCTAssertEqual(s.data.items.map(\.title),["A","B","Edited C"])
        XCTAssertEqual(s.data.spaces,original.spaces);XCTAssertEqual(s.data.activeSpace,original.activeSpace)
        XCTAssertTrue(s.data.ignored.isEmpty)
        XCTAssertEqual(s.data.usage(a).total,1);XCTAssertEqual(s.data.history.first?.id,original.history.first?.id)
        XCTAssertEqual(s.data.items[0].approved,a.approved)
        XCTAssertEqual(try s.library.load().items.map(\.id),[a.id,b.id,c.id])
        XCTAssertFalse(s.canUndoRemoval)
    }
    func testChangedSourceCannotInheritApprovalAndUndoCannotOverwriteNewRegistration()throws {
        let s=store!,a=try script("A")
        s.data.items=[a]
        try s.applyRemoval(show([a]),mode:.records)
        try Data("echo different".utf8).write(to:URL(fileURLWithPath:a.path))
        s.undoRemoval()
        XCTAssertTrue(s.data.items[0].approved.isEmpty)
        try s.applyRemoval(show([a]),mode:.records)
        let replacement=Tool(path:a.path)
        XCTAssertEqual(s.data.insert([replacement],manual:true),1)
        s.undoRemoval();XCTAssertEqual(s.data.items.map(\.id),[replacement.id])
    }
    func testRunningAndWorkflowProtectionWithIndependentRemoval()throws {
        let s=store!,a=try script("A"),b=try script("B"),c=try script("C")
        let flow=Tool.workflow("Steps",steps:[a.id],category:"Samples")
        s.data.items=[a,b,c,flow]
        s.online.insert(b.id)
        let review=try show([a,b,c])
        XCTAssertEqual(review.removable.map(\.id),[c.id])
        try s.applyRemoval(review,mode:.records)
        XCTAssertEqual(s.data.items.map(\.id),[a.id,b.id,flow.id])
        XCTAssertTrue(s.online.contains(b.id))
        let group=try show([a,flow])
        XCTAssertTrue(group.recyclable.isEmpty)
        try s.applyRemoval(group,mode:.records)
        XCTAssertEqual(s.data.items.map(\.id),[b.id])
        s.undoRemoval()
        XCTAssertEqual(try s.data.plan(for:flow).map(\.id),[a.id])
    }
    func testTrashSkipsLinksFoldersDocumentsMissingSharedFilesAndOutputs()throws {
        let s=store!,a=try script("A"),safe=try script("Clean")
        let link=root.appendingPathComponent("alias.command")
        try fm.createSymbolicLink(atPath:link.path,withDestinationPath:a.path)
        let folder=root.appendingPathComponent("folder.sh")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let missing=Tool(path:root.appendingPathComponent("missing.sh").path)
        var shared=Tool(path:root.appendingPathComponent("report.sh").path)
        shared.resultLocation=ResultLocation(path:a.path,kind:.file)
        let document=try Tool.openTarget(root.path,kind:.document)
        let tools=[a,safe,Tool(path:link.path),Tool(path:folder.path),missing,shared,document]
        s.data.items=tools
        let plan=try show(tools)
        XCTAssertEqual(plan.fileCount,1)
        let result=try s.applyRemoval(plan,mode:.trash,trash:recycle)
        XCTAssertEqual(result.removed,[safe.id]);XCTAssertEqual(s.data.items.count,6)
        XCTAssertTrue(fm.fileExists(atPath:a.path));XCTAssertTrue(fm.fileExists(atPath:folder.path))
        XCTAssertFalse(s.canUndoRemoval)
    }
    func testNoChangeOnSameNameReplacementAndNewActivity()throws {
        let s=store!,a=try script("A")
        s.data.items=[a]
        let plan=try show([a])
        try Data("replacement".utf8).write(to:URL(fileURLWithPath:a.path),options:.atomic)
        XCTAssertThrowsError(try s.applyRemoval(plan,mode:.trash,trash:recycle))
        s.sheet=nil
        let next=try show([a]);s.online.insert(a.id)
        XCTAssertThrowsError(try s.applyRemoval(next,mode:.records))
        XCTAssertTrue(fm.fileExists(atPath:a.path));XCTAssertEqual(s.data.items.count,1)
    }
    func testPairRollsBackIfSecondMoveFailsWhileOtherToolSucceeds()throws {
        let s=store!,b=try script("B"),stop=try script("Stop")
        var a=try script("A");a.stopPath=stop.path
        s.data.items=[a,b]
        let plan=try show([a,b]);XCTAssertEqual(plan.fileCount,3)
        let result=try s.applyRemoval(plan,mode:.trash,trash:{p in
            if p==stop.path {throw Issue("Fixture move failed")}
            return try self.recycle(p)
        })
        XCTAssertEqual(result.failed.count,1);XCTAssertEqual(result.removed,[b.id])
        XCTAssertTrue(fm.fileExists(atPath:a.path));XCTAssertTrue(fm.fileExists(atPath:stop.path))
        XCTAssertFalse(fm.fileExists(atPath:b.path))
        XCTAssertEqual(try s.library.load().items.map(\.id),[a.id])
    }
    func testSaveFailureRestoresMovedFilesAndOriginalLibrary()throws {
        let s=store!,a=try script("A"),b=try script("B")
        s.data.items=[a,b]
        let plan=try show([a,b])
        XCTAssertThrowsError(try s.applyRemoval(plan,mode:.trash,trash:recycle,persist:{_ in throw CocoaError(.fileWriteNoPermission)}))
        XCTAssertEqual(s.data.items,[a,b])
        XCTAssertTrue(fm.fileExists(atPath:a.path));XCTAssertTrue(fm.fileExists(atPath:b.path))
    }
    func testHardLinksCannotBeRecycled()throws {
        let a=try script("A")
        let alias=root.appendingPathComponent("Second.sh")
        try fm.linkItem(at:URL(fileURLWithPath:a.path),to:alias)
        XCTAssertNil(RemovalPlan.stamp(a.path))
        XCTAssertNil(RemovalPlan.stamp(alias.path))
    }
}
