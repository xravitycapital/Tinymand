import Foundation
import XCTest
@testable import HubCore

final class KitReuseTests:XCTestCase {
    var root:URL!
    var folder:URL!
    let fm = FileManager.default
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("Kit-" + UUID().uuidString).standardizedFileURL
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        folder = root.appendingPathComponent("Toolkits")
    }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }
    func sample() throws -> ToolKit {
        let src = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try ToolKit.read(src.appendingPathComponent("Examples/Writing-zh-Hans.tinymandkit"))
    }
    func install(_ kit:ToolKit, _ base:Catalog, _ name:String, another:Bool = false) throws -> Catalog {
        try kit.installing(into:base,in:folder,bindings:[:],spaceName:name,useScripts:true,anotherSpace:another) {_ in}
    }
    func directories() throws -> Int {
        try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isDirectoryKey],options:.skipsHiddenFiles)
            .filter { (try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true }.count
    }
    func testRepeatedImportOpensExistingEvenWhenReorderedAndRenamed() throws {
        let kit = try sample()
        var d = try install(kit,Catalog(),"Desk")
        let id = try XCTUnwrap(d.activeSpace)
        let t = d.items[0]
        d.items[0].approved = [t.path:try Script.read(t.path).digest]
        let expected = Array(d.pinned.map(\.id).reversed())
        try d.updateSpace(id:id,name:"My order",members:expected)
        d.selectSpace(nil)
        let match = kit.reuse(in:d,root:folder,bindings:[:],useScripts:true)
        XCTAssertEqual(match.workspace?.id,id)
        let again = try install(kit,d,"Desk")
        XCTAssertEqual(again.activeSpace,id)
        XCTAssertEqual(again.pinned.map(\.id),expected)
        XCTAssertEqual(again.items,d.items)
        XCTAssertEqual(again.spaces.count,1)
        XCTAssertEqual(try directories(),1)
        XCTAssertTrue(again.history.isEmpty)
        try again.items[0].validateTrust()
    }
    func testSecondWorkspaceSharesToolsAndDeletedSpaceCanBeRestored() throws {
        let kit = try sample()
        let first = try install(kit,Catalog(),"One")
        var second = try install(kit,first,"Two",another:true)
        XCTAssertEqual(second.spaces.count,2)
        XCTAssertEqual(second.items,first.items)
        for id in second.spaces.map(\.id) { second.deleteSpace(id) }
        let third = try install(kit,second,"Three")
        XCTAssertEqual(third.items,first.items)
        XCTAssertEqual(third.spaces.count,1)
        XCTAssertEqual(try directories(),1)
    }
    func testModifiedLocalFileStaysUntouchedAndOnlyChangedToolGetsFreshCopy() throws {
        let kit = try sample()
        let d = try install(kit,Catalog(),"Original")
        let match = kit.reuse(in:d,root:folder,bindings:[:],useScripts:true)
        let changed = URL(fileURLWithPath:d.items[0].path)
        let edit = Data("#!/bin/sh\necho myedit\n".utf8)
        try edit.write(to:changed)
        XCTAssertThrowsError(try kit.installing(into:d,in:folder,bindings:[:],spaceName:"Stale",useScripts:true,expectedReuse:match){_ in XCTFail()})
        let next = try install(kit,d,"Revised")
        XCTAssertEqual(next.items.count,4)
        XCTAssertEqual(try Data(contentsOf:changed),edit)
        XCTAssertEqual(Array(next.pinned.dropFirst()),Array(d.pinned.dropFirst()))
        XCTAssertNotEqual(next.pinned.first?.id,d.pinned.first?.id)
        XCTAssertTrue(next.pinned[0].approved.isEmpty)
        XCTAssertEqual(try directories(),2)
    }
    func testSameNamesInUserFolderNeverAutoMatchAndFailedImportPreservesSharedFiles() throws {
        let kit = try sample()
        let outside = root.appendingPathComponent("local.command")
        let text = try XCTUnwrap(kit.scripts["key-1.target"]).text
        try Data(text.utf8).write(to:outside)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:outside.path)
        var base = Catalog()
        let key=kit.layout.keys[0]
        base.items=[Tool(path:outside.path,title:key.title,category:key.category)]
        XCTAssertEqual(kit.reuse(in:base,root:folder,bindings:[:],useScripts:true).count,0)
        var d = try install(kit,base,"Existing")
        XCTAssertEqual(d.items.count,4)
        d.items[1].archivedAt=Date()
        XCTAssertEqual(kit.reuse(in:d,root:folder,bindings:[:],useScripts:true).count,2)
        XCTAssertThrowsError(try kit.installing(into:d,in:folder,bindings:[:],spaceName:"Other",useScripts:true){_ in throw Issue("Simulated failure")})
        XCTAssertEqual(try directories(),1)
        XCTAssertTrue(d.items.allSatisfy{ fm.fileExists(atPath:$0.path) })
    }
    func testWorkflowAndPairedScriptsAreReusedAsAUnit() throws {
        let demo = try sample()
        let base = try install(demo,Catalog(),"Seed")
        var a = base.items[0], b = base.items[1]
        a.stopPath = base.items[2].path
        for path in a.files { a.approved[path] = try Script.read(path).digest }
        b.approved[b.path] = try Script.read(b.path).digest
        let flow = Tool.workflow("Flow",steps:[b.id],category:"Study")
        var sender = Catalog()
        sender.items=[a,b,flow]
        let kit = try ToolKit(catalog:sender,selection:[flow.id,a.id],name:"Mixed",include:[a.id,b.id])
        let first=try install(kit,Catalog(),"First")
        let second=try install(kit,first,"Second",another:true)
        XCTAssertEqual(second.items,first.items)
        XCTAssertEqual(second.spaces.count,2)
        XCTAssertEqual(second.items.filter(\.isWorkflow).count,1)
        XCTAssertEqual(second.pinned[1].files.count,2)
        let stop = try XCTUnwrap(second.pinned[1].stopPath)
        try Data("#!/bin/sh\necho different\n".utf8).write(to:URL(fileURLWithPath:stop))
        let third=try install(kit,second,"Third")
        XCTAssertEqual(third.items.count,first.items.count+1)
        XCTAssertNotEqual(third.pinned[1].path,first.pinned[1].path)
        XCTAssertNotEqual(third.pinned[1].stopPath,first.pinned[1].stopPath)
    }
    func testCompatibilityAndFileCounts() throws {
        let kit = try sample()
        XCTAssertEqual(kit.requiredFileCount,0)
        for ext in ["tinymandkit","taprowkit","TINYMANDKIT","TAPROWKIT"] {
            let url=root.appendingPathComponent("Desk."+ext)
            try kit.write(to:url)
            XCTAssertTrue(ToolKit.isKitURL(url))
            XCTAssertEqual(try ToolKit.read(url).scripts.count,3)
        }
        XCTAssertFalse(ToolKit.isKitURL(URL(string:"https://example.com/demo.tinymandkit")!))
        XCTAssertEqual(Address(URL(string:"tinymand://pad")!),.pad)
        XCTAssertEqual(Address(URL(string:"taprow://pad")!),.pad)
        var partial=kit
        partial.scripts.removeValue(forKey:"key-1.target")
        XCTAssertEqual(partial.requiredFileCount,1)
    }
}

extension KitReuseTests {
    func testReimportPreservesLocalTitleCategoryAndRunMode() throws {
        let kit = try sample()
        var d = try install(kit,Catalog(),"Original")
        d.items[0].title = "My editor"
        d.items[0].category = "Notes"
        d.items[0].mode = .terminal
        d.items[0].approved = [:]
        let next = try install(kit,d,"Copy")
        XCTAssertEqual(next.spaces.count,1)
        XCTAssertEqual(next.items,d.items)
        XCTAssertEqual(try directories(),1)
    }
}
