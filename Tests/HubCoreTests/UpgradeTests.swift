import Foundation
import XCTest
@testable import HubCore

final class UpgradeTests:XCTestCase {
    private let fm = FileManager.default
    private var root:URL!
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("upgrade-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }
    private func script(_ name:String,body:String = "echo sample") throws -> Tool {
        let url = root.appendingPathComponent(name)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(("#!/bin/sh\n"+body+"\n").utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        var tool = Tool(path:url.path,category:"Example")
        tool.approved[url.path] = try Script.read(url.path).digest
        return tool
    }
    func testLegacyAndProposedRegistrationsNeverGrantApprovalOrProbe() throws {
        let tool = try script("demo.sh")
        var request = Registration(path:tool.path)
        XCTAssertNil(try request.tool().localPage)
        request.pagePath = "/desk"; request.port = 8111; request.monitor = Monitor(httpPath:"/health")
        request.scriptOpensPage = true; request.workspace = "Writing"
        let folder = Library(folder:root.appendingPathComponent("Test"))
        try folder.enqueue(request)
        let pending = try XCTUnwrap(folder.pending().first?.1)
        XCTAssertTrue(pending.approved.isEmpty); XCTAssertNil(pending.allowPortCheck)
        XCTAssertEqual(pending.localPage?.absoluteString,"http://127.0.0.1:8111/desk")
        XCTAssertEqual(pending.suggestedSpace,"Writing")
        XCTAssertEqual(pending.scriptOpensPage,true)
        var d = Catalog(); d.items = [tool]
        d.welcome([pending])
        XCTAssertEqual(d.items,[tool]); XCTAssertTrue(d.spaces.isEmpty)
    }
    func testRegistrationRejectsAmbiguousAndRemoteTargets() throws {
        var r = Registration(path:try script("web.sh").path)
        r.pagePath = "/"
        XCTAssertThrowsError(try r.tool())
        r.port = 9000
        for path in ["/../api","//host","https://example.org","/message?key=123"] { r.pagePath = path; XCTAssertThrowsError(try r.tool()) }
        r.pagePath = "/"; r.resultLocation = ResultLocation(path:"/tmp/x",kind:.file)
        XCTAssertThrowsError(try r.tool())
        r.pagePath = nil; r.port = nil; r.reportsResult = true
        XCTAssertThrowsError(try r.tool())
        r.resultLocation = ResultLocation(path:"/tmp/../other",kind:.folder)
        XCTAssertThrowsError(try r.tool())
        r.resultLocation = ResultLocation(path:root.path,kind:.folder)
        XCTAssertTrue(try r.tool().reportsResult == true)
        r.workspace = "Bad\nSpace"; XCTAssertThrowsError(try r.tool())
    }
    func testManifestRejectsInjectedTrustAndNestedProbeFields() throws {
        let f = try script("demo.sh"), target = root.appendingPathComponent("demo.json")
        var request = Registration(path:f.path)
        request.resultLocation = ResultLocation(path:root.path,kind:.folder)
        request.reportsResult = true; request.workspace = "Notes"
        let bytes = try JSONEncoder().encode(Manifest(entries:[request]))
        try bytes.write(to:target)
        XCTAssertEqual(try Manifest.read(target).validate().first?.suggestedSpace,"Notes")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        var entry = (object["entries"] as! [[String:Any]])[0]
        entry["monitor"] = ["url":"https://example.org"]
        object["entries"] = [entry]
        try JSONSerialization.data(withJSONObject:object).write(to:target)
        XCTAssertThrowsError(try Manifest.read(target))
        entry["approved"] = ["path":"digest"]; entry.removeValue(forKey:"monitor")
        let library = Library(folder:root)
        try fm.createDirectory(at:library.inbox,withIntermediateDirectories:true)
        try JSONSerialization.data(withJSONObject:entry).write(to:library.inbox.appendingPathComponent("forge.json"))
        XCTAssertTrue(try library.pending().isEmpty)
    }
    func testReviewChangesSummarizedWithoutSavingTextOrArguments() throws {
        let a = try script("first.sh",body:"python3 ./run.py --secret privateExampleValue")
        var b = try script("other.sh",body:"node ./app.js\nrm project.tmp")
        b.mode = .terminal
        let before = ReviewBaseline(a,scripts:try a.files.map(Script.read))
        let after = ReviewBaseline(b,scripts:try b.files.map(Script.read))
        XCTAssertEqual(Set(after.changes(from:before).map(\.field)),Set(["调用程序","依赖","路径","风险类别","运行方式"]))
        XCTAssertTrue(before.changes(from:before).isEmpty)
        let text = String(decoding:try JSONEncoder().encode(before),as:UTF8.self)
        XCTAssertFalse(text.contains("privateExampleValue")); XCTAssertFalse(text.contains("--secret"))
    }
    func testSortAcrossPagesLeavesOtherSpaceAndArchivedKeysAlone() throws {
        var d = Catalog()
        d.items = try (0..<9).map { try script("tool-\($0).sh") }
        let ids = d.items.map(\.id)
        d.pin(ids)
        try d.updateSpace(id:nil,name:"One",members:ids)
        let one = d.activeSpace
        try d.updateSpace(id:nil,name:"Two",members:ids)
        let two = d.activeSpace
        d.items[2].archivedAt = Date()
        d.moveKey(ids[0],to:6,in:two)
        XCTAssertEqual(d.pinned[6].id,ids.first)
        XCTAssertEqual(d.currentSpace?.toolIDs[2],ids[2])
        d.selectSpace(one)
        d.moveKey(ids[0],to:6,in:two)
        XCTAssertEqual(d.currentSpace?.toolIDs,ids)
        d.selectSpace(nil); XCTAssertEqual(d.pinned.first?.id,ids.first)
    }
    func testManualBackupRestoresLocalConfigurationOnly() throws {
        var item = try script("a.sh",body:"echo DoNotCopyScript")
        item.stopIdentity = StopIdentity(programs:["node"],arguments:["app.js"])
        item.allowPortCheck = true; item.note = "DoNotCopyNote"
        item.baseline = ReviewBaseline(item,scripts:try item.files.map(Script.read))
        item.link(Conversation(title:"DoNotCopyChat"),to:item.path)
        let flow = Tool.workflow("Flow",steps:[item.id],category:"Notes")
        var d = Catalog(); d.items = [item,flow]; d.pin([item.id])
        d.markUsed(item,.start)
        d.record(Record(tool:item,action:.start,result:"OK",output:"DoNotCopyOutput"))
        d.readChats = true; d.roots = [root.path]
        try d.updateSpace(id:nil,name:"Office",members:[flow.id,item.id])
        let f = root.appendingPathComponent("test.tinymandbackup")
        try ManualBackup(d).write(to:f)
        XCTAssertThrowsError(try ManualBackup(d).write(to:f))
        let after = try ManualBackup.read(f).catalog
        XCTAssertEqual(after.pinned.map(\.id),d.pinned.map(\.id))
        XCTAssertEqual(after.spaces,d.spaces)
        XCTAssertEqual(after.usage(item).total,1)
        XCTAssertTrue(after.history.isEmpty && after.roots.isEmpty)
        XCTAssertTrue(after.readChats == false && !after.monitor)
        XCTAssertTrue(after.items.allSatisfy { $0.approved.isEmpty && $0.origins == nil && $0.stopIdentity == nil && $0.allowPortCheck == nil && $0.baseline == nil })
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(after),as:UTF8.self).contains("DoNotCopy"))
        XCTAssertThrowsError(try after.reviewToken(for:flow))
    }
    func testCorruptBackupAndForgedTrustNeverRestored() throws {
        var d = Catalog(); d.items = [try script("a.sh")]
        let f = root.appendingPathComponent("test.tinymandbackup")
        try ManualBackup(d).write(to:f)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:f)) as? [String:Any])
        json["payload"] = try JSONEncoder().encode(d).base64EncodedString()
        try JSONSerialization.data(withJSONObject:json).write(to:f)
        XCTAssertThrowsError(try ManualBackup.read(f))
        d.items.append(d.items[0])
        XCTAssertThrowsError(try ManualBackup(d))
    }
    func testAtomicRecoveryProtectsOriginalWhenReplacementFails() throws {
        let lib = Library(folder:root.appendingPathComponent("library"))
        var d = Catalog(); d.items = [try script("item.sh")]; try lib.save(d)
        let prior = try Data(contentsOf:lib.catalog)
        var broken = d
        broken.workspaces = [Workspace(name:"",toolIDs:[])]
        XCTAssertThrowsError(try lib.replaceSafely(broken))
        XCTAssertEqual(try Data(contentsOf:lib.catalog),prior)
        let copy = try XCTUnwrap(lib.replaceSafely(ManualBackup(d).catalog))
        XCTAssertEqual(try Data(contentsOf:copy),prior)
        XCTAssertTrue(try lib.load().items[0].approved.isEmpty)
    }
    func testProjectRepairPreservesReferencesAndInvalidatesFlow() throws {
        let a = try script("Old/run.sh")
        var f = Tool.workflow("Daily",steps:[a.id],category:"Test")
        var d = Catalog(); d.items = [a]; f.approved[f.path] = try d.reviewToken(for:f); d.items.append(f)
        d.markUsed(a,.start); d.record(Record(tool:a,action:.start,result:"OK"))
        try d.updateSpace(id:nil,name:"Papers",members:[a.id,f.id])
        let target = root.appendingPathComponent("New")
        try fm.moveItem(at:root.appendingPathComponent("Old"),to:target)
        let preview = try ProjectRepair(catalog:d,root:target)
        XCTAssertEqual(preview.rows.first?.state,.matched)
        let after = try preview.applying([a.id],to:d)
        XCTAssertTrue(after.items.allSatisfy { $0.approved.isEmpty })
        XCTAssertEqual(after.pinned.map(\.id),[a.id,f.id]); XCTAssertEqual(after.history.first?.tool,a.id)
        XCTAssertEqual(after.usage(a).total,1); XCTAssertNil(after.items[0].stopIdentity)
        XCTAssertNil(after.items[0].allowPortCheck)
        XCTAssertEqual(after.items[0].path,target.appendingPathComponent("run.sh").path)
        XCTAssertEqual(after.items[1].action?.steps,[a.id])
        try Data("new content".utf8).write(to:target.appendingPathComponent("run.sh"))
        XCTAssertThrowsError(try preview.applying([a.id],to:d))
    }
    func testRepairRequiresUnambiguousMapping() throws {
        var d = Catalog()
        let a = try script("Old/a.sh"), b = try script("Old/b.sh")
        d.items = [a,b]
        try fm.removeItem(at:root.appendingPathComponent("Old"))
        _ = try script("New/one/a.sh"); _ = try script("New/two/a.sh")
        d.items.append(try script("New/b.sh"))
        let preview = try ProjectRepair(catalog:d,root:root.appendingPathComponent("New"))
        XCTAssertEqual(preview.rows.map(\.state),[.ambiguous,.conflict])
        XCTAssertThrowsError(try preview.applying([a.id,b.id],to:d))
    }
    func testReportedFilesRequireFreshOutputInsideChosenFolder() throws {
        let folder = ResultLocation(path:root.path,kind:.folder)
        let old = root.appendingPathComponent("2026-12-10.csv")
        try Data("old".utf8).write(to:old)
        for name in ["../file","2026-12-10.csv","/tmp/outside","nested/file","a\nb","missing","alias"] {
            let run = try XCTUnwrap(ResultChannel(folder:folder))
            defer { run.cleanup() }
            if name == "alias" { try fm.createSymbolicLink(at:root.appendingPathComponent(name),withDestinationURL:old) }
            try Data(name.utf8).write(to:run.receipt)
            XCTAssertNil(run.verifiedFile(),name)
        }
        let run = try XCTUnwrap(ResultChannel(folder:folder))
        defer { run.cleanup() }
        try Data("changed".utf8).write(to:old)
        try Data("2026-12-10.csv\n".utf8).write(to:run.receipt)
        XCTAssertEqual(run.verifiedFile()?.0.path,old.path)
    }
    func testVersionComparisonAndSourceAreStrict() throws {
        XCTAssertTrue(try XCTUnwrap(ReleaseVersion("1.10.0")) > XCTUnwrap(ReleaseVersion("v1.2.0")))
        for name in ["../1.2.0","1.0","v1.2.0-beta","2.0.0/../extra","01.2.0"] { XCTAssertNil(ReleaseVersion(name)) }
        let stable = try ReleaseVersion.published(Data(#"{"tag_name":"v1.2.1","draft":false,"prerelease":false}"#.utf8))
        XCTAssertEqual(stable.source.absoluteString,"https://github.com/xravitycapital/Tinymand/releases/tag/v1.2.1")
        XCTAssertThrowsError(try ReleaseVersion.published(Data(#"{"tag_name":"v2.0.0","draft":true,"prerelease":false}"#.utf8)))
    }
}
