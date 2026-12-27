import Foundation
import XCTest
@testable import HubCore

final class WorkspaceKitTests:XCTestCase {
    let fm = FileManager.default
    var folder:URL!
    override func setUpWithError() throws {
        folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:folder) }
    func script(_ name:String,_ body:String = "echo ok") throws -> Tool {
        let url = folder.appendingPathComponent(name + ".command")
        try Data(("#!/bin/zsh -f\n" + body + "\n").utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        var tool = Tool(path:url.path,title:name,category:"Writing")
        tool.approved[tool.path] = try Script.read(tool.path).digest
        return tool
    }
    func testPreservesPreWorkspaceFavorites() throws {
        let library = Library(folder:folder)
        var data = Catalog()
        var a = try script("A"); a.position = 1; a.favorite = true
        var b = try script("B"); b.position = 0; b.favorite = true
        let c = try script("C")
        data.items = [a,b,c]
        try library.save(data)
        var d = try library.load()
        XCTAssertTrue(d.spaces.isEmpty)
        XCTAssertEqual(d.pinned.map(\.title),["B","A"])
        try d.updateSpace(id:nil,name:"Class",members:[c.id,a.id])
        let first = d.activeSpace
        d.move(a,by:-1)
        XCTAssertEqual(d.pinned.map(\.title),["A","C"])
        try d.updateSpace(id:nil,name:"Study",members:[a.id])
        d.pin([b.id,b.id])
        d.togglePinned(a.id)
        XCTAssertEqual(d.pinned.map(\.title),["B"])
        d.selectSpace(first)
        try library.save(d)
        d = try library.load()
        XCTAssertEqual(d.currentSpace?.name,"Class")
        XCTAssertEqual(d.pinned.map(\.title),["A","C"])
        XCTAssertEqual(d.items[0].approved,a.approved)
        d.deleteSpace(try XCTUnwrap(first))
        XCTAssertNil(d.activeSpace)
        XCTAssertEqual(d.pinned.map(\.title),["B","A"])
        XCTAssertEqual(d.items.count,3)
    }
    func testDuplicateAndMissingKeysRejected() throws {
        var d = Catalog(); let t = try script("A")
        d.items = [t]
        try d.updateSpace(id:nil,name:"Typing",members:[t.id])
        XCTAssertThrowsError(try d.updateSpace(id:nil,name:" typing ",members:[]))
        XCTAssertThrowsError(try d.updateSpace(id:nil,name:"Empty",members:[UUID()]))
        XCTAssertThrowsError(try d.updateSpace(id:nil,name:"Repeat",members:[t.id,t.id]))
        d.items[0].archivedAt = Date()
        XCTAssertTrue(d.pinned.isEmpty)
        d.items[0].archivedAt = nil
        XCTAssertEqual(d.pinned.count,1)
        d.remove(t)
        XCTAssertTrue(d.currentSpace!.toolIDs.isEmpty)
    }
    func testKitDefaultIsPortableAndContainsNoApproval() throws {
        var d = Catalog()
        var a = try script("Test","echo hidden-message")
        a.note = "private-note"; a.link(Conversation(title:"private-chat"),to:a.path)
        a.port = 7999; a.monitorConfig = Monitor(label:"private.launchd")
        d.items = [a]; d.markUsed(a,.start)
        let kit = try ToolKit(catalog:d,selection:[a.id],name:"Personal")
        let url = folder.appendingPathComponent("example.taprowkit")
        try kit.write(to:url)
        XCTAssertTrue(try ToolKit.read(url).scripts.isEmpty)
        let content = try String(contentsOf:url,encoding:.utf8)
        for value in [folder.path,"hidden-message","private-note","private-chat","private.launchd","7999","history","approved","counts",a.id.uuidString] {
            XCTAssertFalse(content.contains(value))
        }
        var saved = false
        let result = try kit.installing(into:Catalog(),in:folder,bindings:["key-1.target":a.path],spaceName:"Personal",useScripts:false) { _ in saved = true }
        XCTAssertTrue(saved)
        XCTAssertEqual(result.pinned.count,1)
        XCTAssertTrue(result.pinned[0].approved.isEmpty)
        XCTAssertNil(result.pinned[0].port)
        XCTAssertFalse(result.pinned[0].favorite)
    }
    func testPairAndWorkflowRoundTripWithoutExecution() throws {
        var d = Catalog()
        var a = try script("Server","touch should-not-run")
        let stop = try script("Off")
        a.stopPath = stop.path; a.approved[stop.path] = stop.approved[stop.path]
        let b = try script("Step","open notes.txt")
        let flow = Tool.workflow("Chain",steps:[b.id],category:"Project")
        d.items = [a,b,flow]
        let kit = try ToolKit(catalog:d,selection:[flow.id,a.id],name:"Class",include:[a.id,b.id])
        XCTAssertEqual(kit.scripts.count,3)
        XCTAssertTrue(kit.needsFiles.isEmpty)
        let result = try kit.installing(into:Catalog(),in:folder,bindings:[:],spaceName:"Class",useScripts:true) { _ in }
        XCTAssertEqual(result.pinned.map(\.title),["Chain","Server"])
        XCTAssertEqual(try result.plan(for:result.pinned[0]).first?.title,"Step")
        XCTAssertTrue(result.items.allSatisfy { $0.approved.isEmpty && $0.origins == nil && $0.stopIdentity == nil })
        let pair = result.pinned[1]
        XCTAssertEqual(pair.files.count,2)
        XCTAssertEqual(try Script.read(pair.path).source,try Script.read(a.path).source)
        XCTAssertThrowsError(try pair.validateTrust())
        XCTAssertFalse(fm.fileExists(atPath:URL(fileURLWithPath:pair.path).deletingLastPathComponent().appendingPathComponent("should-not-run").path))
        XCTAssertThrowsError(try kit.installing(into:Catalog(),in:folder,bindings:[:],spaceName:"No",useScripts:false) { _ in })
    }
    func testRejectsTamperAndBadLocations() throws {
        var d = Catalog()
        let a = try script("test")
        d.items = [a]
        var kit = try ToolKit(catalog:d,selection:[a.id],name:"Test",include:[a.id])
        let raw = String(decoding:try JSONEncoder().encode(kit),as:UTF8.self)
        let bad = try JSONDecoder().decode(ToolKit.self,from:Data(raw.replacingOccurrences(of:"echo ok",with:"echo modified").utf8))
        XCTAssertThrowsError(try bad.validate())
        kit.scripts["../outside"] = ToolKit.Attachment("#!/bin/sh\necho hi")
        XCTAssertThrowsError(try kit.validate())
        XCTAssertFalse(ToolKit.portable("api_key = testvalue"))
        XCTAssertFalse(ToolKit.portable("/Users/example/project"))
        XCTAssertThrowsError(try ToolKit(catalog:d,selection:[a.id],name:"Test",about:"/Volumes/Example"))
        d.items[0].approved = [:]
        XCTAssertThrowsError(try ToolKit(catalog:d,selection:[a.id],name:"Test",include:[a.id]))
    }
    func testFailedInstallRollsBackItsOwnFiles() throws {
        var d = Catalog()
        let a = try script("One")
        d.items = [a]
        let kit = try ToolKit(catalog:d,selection:[a.id],name:"Import",include:[a.id])
        let output = folder.appendingPathComponent("kits")
        XCTAssertThrowsError(try kit.installing(into:d,in:output,bindings:[:],spaceName:"Import",useScripts:true) { _ in throw Issue("simulated failure") })
        XCTAssertEqual(try fm.contentsOfDirectory(atPath:output.path),[])
        XCTAssertTrue(fm.fileExists(atPath:a.path))
        let reused = try kit.installing(into:d,in:output,bindings:["key-1.target":a.path],spaceName:"Import",useScripts:false) { _ in }
        XCTAssertEqual(reused.items.count,1)
        XCTAssertEqual(reused.pinned.first?.id,a.id)
        XCTAssertEqual(reused.items[0],a)
    }
}

extension WorkspaceKitTests {
    func testNewVersionPreservesV2BackupAndOrder() throws {
        let lib = Library(folder:folder)
        var d = Catalog()
        let t = try script("Read")
        d.items = [t]; try lib.save(d)
        let first = try Data(contentsOf:lib.catalog)
        d = try lib.load()
        try d.updateSpace(id:nil,name:"My desk",members:[t.id])
        try lib.save(d)
        let loaded = try lib.load()
        XCTAssertEqual(loaded.version,3)
        XCTAssertEqual(loaded.pinned.first?.id,t.id)
        XCTAssertEqual(first,try Data(contentsOf:folder.appendingPathComponent("catalog.before-v3.json")))
    }
    func testLocalPageAndMissingInterpreter() throws {
        var t = try script("Check")
        t.port = 9911
        t.pagePath = "/dashboard"
        XCTAssertEqual(t.localPage?.absoluteString,"http://127.0.0.1:9911/dashboard")
        for invalid in ["//remote.com","http://elsewhere/path","/../path","/a?b=c"] {
            t.pagePath = invalid; XCTAssertNil(t.localPage)
        }
        try Data("#!/missing/fakeInterpreter\necho example\n".utf8).write(to:URL(fileURLWithPath:t.path))
        XCTAssertEqual(Readiness.inspect(t).missing,["fakeInterpreter"])
    }
    func testWorkspaceLayoutKeepsDefaultFavoriteAsDependency() throws {
        var d = Catalog()
        var t = try script("Launch")
        t.favorite = true
        let flow = Tool.workflow("Morning",steps:[t.id],category:"Work")
        d.items = [t,flow]
        try d.updateSpace(id:nil,name:"Team",members:[flow.id])
        let keys = try Layout(d,onlyFavorites:true).keys
        XCTAssertEqual(keys.count,2)
        XCTAssertEqual(keys.map(\.favorite),[true,false])
        XCTAssertEqual(keys[0].steps,[keys[1].id])
    }
}

extension WorkspaceKitTests {
    func testWorkflowBindingRequiresExplicitConsentAndNewReview() throws {
        var d = Catalog()
        var t = try script("Draft","open notes.txt")
        t.mode = .managed
        let flow = Tool.workflow("Study",steps:[t.id],category:"Office")
        d.items = [t,flow]
        let kit = try ToolKit(catalog:d,selection:[flow.id],name:"A")
        let key = try XCTUnwrap(kit.layout.keys.last)
        let map = [try XCTUnwrap(key.target):t.path]
        t.mode = .terminal
        t.approvedSignals = ["test"]
        d.items = [t]
        XCTAssertEqual(kit.bindingConflict(for:key,in:d,bindings:map,useScripts:false),.requiresBackground(t))
        XCTAssertThrowsError(try kit.installing(into:d,in:folder,bindings:map,spaceName:"A",useScripts:false) { _ in XCTFail() })
        XCTAssertEqual(d.items.first,t)
        let result = try kit.installing(into:d,in:folder,bindings:map,spaceName:"A",useScripts:false,approvedConversions:[t.id]) { _ in }
        XCTAssertEqual(result.items[0].id,t.id)
        XCTAssertEqual(result.items[0].mode,.managed)
        XCTAssertTrue(result.items[0].approved.isEmpty)
        XCTAssertNil(result.items[0].approvedSignals)
        XCTAssertThrowsError(try result.reviewToken(for:result.pinned[0]))
        XCTAssertTrue(result.history.isEmpty)
        d.items[0].archivedAt = Date()
        XCTAssertEqual(kit.bindingConflict(for:key,in:d,bindings:map,useScripts:false),.archived(t.title))
        d.items[0].archivedAt = nil
        try Data("#!/bin/bash\nsudo echo example\n".utf8).write(to:URL(fileURLWithPath:t.path))
        XCTAssertEqual(kit.bindingConflict(for:key,in:d,bindings:map,useScripts:false),.invalidStep(t.title))
        XCTAssertThrowsError(try kit.installing(into:d,in:folder,bindings:map,spaceName:"A",useScripts:false,approvedConversions:[t.id]) { _ in XCTFail() })
    }

    func testShareRedactionAndDependencyHints() throws {
        for value in ["密码=示例值","令牌=示例值","口令：示例值","xoxb-" + String(repeating:"a",count:22),"eyJ" + String(repeating:"b",count:30),"note@example.test","密钥是示例值","password is example"] {
            XCTAssertFalse(ToolKit.portable(value),value)
        }
        XCTAssertFalse(ToolKit.portable(String(repeating:"z",count:1_048_576)))
        XCTAssertTrue(ToolKit.portable("#!/bin/sh\nopen -b com.apple.TextEdit"))
        for line in ["cd \"$(dirname \"$0\")\"","source env.sh","python3 app.py","node dist/app.js","./run.command"] {
            XCTAssertTrue(ToolKit.hasRelativeFiles(line),line)
        }
        XCTAssertFalse(ToolKit.hasRelativeFiles("open -b com.apple.TextEdit"))
        var t = try script("Write")
        t.keyTitle = "name@example.test"
        XCTAssertThrowsError(try ToolKit.validateLabels(t)) { e in
            XCTAssertTrue(e.localizedDescription.contains("caption"))
            XCTAssertTrue(e.localizedDescription.contains("Write"))
        }
    }
}

extension WorkspaceKitTests {
    func testOrdinaryReportRequiresConsentForOldNewAndBundledSteps() throws {
        let t = try script("Report","python3 report.py")
        let flow = Tool.workflow("Prepare",steps:[t.id],category:"Desk")
        var sender = Catalog(); sender.items = [t,flow]
        let kit = try ToolKit(catalog:sender,selection:[flow.id],name:"Desk",include:[t.id])
        let key = try XCTUnwrap(kit.layout.keys.last)
        let local = [try XCTUnwrap(key.target):t.path]
        var existing = t; existing.mode = .terminal
        var receiver = Catalog(); receiver.items = [existing]
        var signatures = Set<String>()
        for (base,useScripts) in [(receiver,false),(Catalog(),false),(Catalog(),true)] {
            let conflict = kit.bindingConflict(for:key,in:base,bindings:local,useScripts:useScripts)
            guard case .uncertain(_,let id,let signature) = conflict else { return XCTFail("Missing choice") }
            XCTAssertEqual(id,base.items.first?.id)
            XCTAssertTrue(signatures.insert(signature).inserted)
            let conversions = Set(base.items.map(\.id))
            XCTAssertThrowsError(try kit.installing(into:base,in:folder,bindings:local,spaceName:"Desk",useScripts:useScripts,approvedConversions:conversions) { _ in XCTFail() })
            let result = try kit.installing(into:base,in:folder,bindings:local,spaceName:"Desk",useScripts:useScripts,approvedConversions:conversions,approvedUncertain:[signature]) { _ in }
            let first = try XCTUnwrap(result.plan(for:result.pinned[0]).first)
            XCTAssertEqual(first.mode,.managed)
            XCTAssertTrue(first.approved.isEmpty)
            XCTAssertTrue(result.history.isEmpty)
        }
        try Data("#!/bin/zsh -f\npython3 other.py\n".utf8).write(to:URL(fileURLWithPath:t.path))
        XCTAssertThrowsError(try kit.installing(into:receiver,in:folder,bindings:local,spaceName:"Desk",useScripts:false,approvedConversions:[existing.id],approvedUncertain:signatures) { _ in XCTFail() })
        try Data("#!/bin/zsh -f\nread input\n".utf8).write(to:URL(fileURLWithPath:t.path))
        for base in [Catalog(),receiver] {
            XCTAssertEqual(kit.bindingConflict(for:key,in:base,bindings:local,useScripts:false),.invalidStep(t.title))
            XCTAssertThrowsError(try kit.installing(into:base,in:folder,bindings:local,spaceName:"Desk",useScripts:false,approvedConversions:[existing.id],approvedUncertain:signatures) { _ in XCTFail() })
        }
        var interactive = kit
        interactive.scripts[key.target!] = ToolKit.Attachment("#!/bin/sh\nread answer\n")
        XCTAssertEqual(interactive.bindingConflict(for:key,in:Catalog(),bindings:[:],useScripts:true),.invalidStep(t.title))
        XCTAssertThrowsError(try interactive.installing(into:Catalog(),in:folder,bindings:[:],spaceName:"Desk",useScripts:true) { _ in XCTFail() })
    }

    func testLegacyLayoutImportsIntoActiveWorkspace() throws {
        let a = try script("Project")
        let b = try script("Writing")
        var receiver = Catalog()
        receiver.items = [b]; receiver.pin([b.id])
        try receiver.updateSpace(id:nil,name:"Desk",members:[])
        var sender = Catalog()
        sender.items = [a]; sender.pin([a.id])
        let layout = try Layout(sender)
        let next = try layout.restored(bindings:["key-1.target":a.path],selected:["key-1"],into:receiver)
        XCTAssertEqual(next.currentSpace?.name,"Desk")
        XCTAssertEqual(next.pinned.map(\.title),["Project"])
        XCTAssertEqual(next.defaultKeys.map(\.id),[b.id])
    }
}

extension WorkspaceKitTests {
    func testPackageCannotSupplyOrReuseValidationDecisions() throws {
        var catalog = Catalog()
        let item = try script("Simple","python3 app.py")
        catalog.items = [item]
        var kit = try ToolKit(catalog:catalog,selection:[item.id],name:"Simple",include:[item.id])
        XCTAssertTrue(kit.mayNeedProject)
        XCTAssertEqual(kit.requiredTools,["python3"])
        let encoded = try JSONEncoder().encode(kit)
        XCTAssertFalse(String(decoding:encoded,as:UTF8.self).contains("cache"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:encoded) as? [String:Any])
        json["scripts"] = ["key-1.target":["text":"#!/bin/sh\necho modified","sha256":"incorrect","cache":["valid":true],"valid":true] as [String:Any]]
        let malicious = try JSONDecoder().decode(ToolKit.self,from:JSONSerialization.data(withJSONObject:json))
        XCTAssertThrowsError(try malicious.validate())
        kit.scripts["key-1.target"] = ToolKit.Attachment("#!/bin/sh\n密码=示例")
        XCTAssertThrowsError(try kit.validate())
        XCTAssertTrue(kit.requiredTools.isEmpty)
    }
}
