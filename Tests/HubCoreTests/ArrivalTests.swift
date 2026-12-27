import XCTest
@testable import HubCore

/// New files are noticed, and noticing them changes nothing else.
final class ArrivalTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        // FSEvents reports real paths, without the /var shortcut.
        root = URL(fileURLWithPath:"/private/tmp").appendingPathComponent("TinymandArrival-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:root) }
    @discardableResult private func write(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data("#!/bin/bash\necho ok\n".utf8).write(to:url); return url
    }
    func testWatcherReportsOnlyNewCommandFilesAndCanContinueLater() throws {
        final class Seen: @unchecked Sendable { let lock = NSLock(); var names = Set<String>(); func add(_ n: [String]) { lock.withLock { names.formUnion(n) } }; var all: Set<String> { lock.withLock { names } } }
        let seen = Seen(), one = expectation(description:"first"); one.assertForOverFulfill = false
        var watch = FolderWatch([root.path],suffix:".command",delay:0.1) { seen.add($0); one.fulfill() }
        XCTAssertNotNil(watch)
        Thread.sleep(forTimeInterval:0.5)
        try write("notes.txt"); let first = try write("a/first.command")
        wait(for:[one],timeout:10)
        XCTAssertEqual(seen.all,[first.path])
        let place = try XCTUnwrap(watch?.position); XCTAssertGreaterThan(place,0)
        watch = nil
        let missed = try write("b/missed.command")
        let later = Seen(), two = expectation(description:"later"); two.assertForOverFulfill = false
        let again = FolderWatch([root.path],suffix:".command",since:place,delay:0.1) { later.add($0); if later.all.contains(missed.path) { two.fulfill() } }
        wait(for:[two],timeout:10)
        withExtendedLifetime(again) {}
    }
    func testOnlyOrdinaryFilesInOrdinaryFoldersCount() throws {
        let good = try write("project/tool.command").path
        XCTAssertTrue(Arrivals.accepts(good,under:[root.path]))
        for name in [".hidden/a.command","node_modules/a.command","tests/a.command","build/a.command","App.app/a.command","project/plain.sh"] {
            XCTAssertFalse(Arrivals.accepts(try write(name).path,under:[root.path]),name)
        }
        XCTAssertFalse(Arrivals.accepts(good,under:["/Users/someone-else"]))
        XCTAssertFalse(Arrivals.accepts(root.path + "/gone.command",under:[root.path]))
    }
    func testWelcomeNeverConfirmsPinsOrOverwrites() {
        var c = Catalog()
        var old = Tool(path:"/x/old.command",title:"旧",category:"其他"); old.approved = ["/x/old.command":"d"]
        c.items = [old]
        let new = Tool(path:"/x/new.command",title:"猜的名字",category:"其他")
        XCTAssertEqual(c.welcome([new,Tool(path:"/x/old.command",title:"改名",category:"其他")]),[new.id])
        XCTAssertEqual(c.items.first?.title,"旧")
        XCTAssertEqual(c.arrived.map(\.id),[new.id])
        XCTAssertTrue(c.arrived.allSatisfy { $0.approved.isEmpty && !$0.favorite })
        // The assistant registers the same file with a better name a moment later.
        var named = Tool(path:"/x/new.command",title:"整理发票",category:"其他"); named.stopPath = "/x/stop.command"
        XCTAssertTrue(c.welcome([named]).isEmpty)
        XCTAssertEqual(c.items.count,2); XCTAssertEqual(c.arrived.first?.title,"整理发票"); XCTAssertEqual(c.arrived.first?.id,new.id)
        c.settle(new.id); XCTAssertTrue(c.arrived.isEmpty); XCTAssertEqual(c.items.count,2)
    }
    func testOldLibraryWithoutArrivalsStillLoads() throws {
        var c = Catalog(); c.items = [Tool(path:"/x/a.command",title:"a",category:"其他")]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(c)) as? [String:Any]); json["arrivals"] = nil
        XCTAssertTrue(try JSONDecoder().decode(Catalog.self,from:JSONSerialization.data(withJSONObject:json)).arrived.isEmpty)
    }
    func testSecretsAreHidden() {
        let text = Excerpt.redact("Authorization: Bearer abcdef1234567890abcd\npassword=hunter22\nhttps://me:pa55word@host.test/x\n\"api_key\": \"zz99zz99zz99\"\nNo such file: /tmp/a")
        for secret in ["abcdef1234567890abcd","hunter22","pa55word","zz99zz99zz99"] { XCTAssertFalse(text.contains(secret),secret) }
        XCTAssertTrue(text.contains("No such file: /tmp/a"))
    }
    func testAddressesOnlyNameSomethingToShow() {
        let id = UUID()
        XCTAssertEqual(Address(Address.tool(id).url),.tool(id)); XCTAssertEqual(Address(Address.pad.url),.pad)
        for bad in ["taprow://run/\(id)","taprow://tool/x","https://tool/\(id)","file:///tmp/a.command"] { XCTAssertNil(Address(URL(string:bad)!),bad) }
    }
    func testWidgetFileHoldsNoPathsOrNotes() throws {
        var t = Tool(path:"/Users/someone/secret/run.command",title:"周报",category:"内容生产"); t.note = "私人说明"
        let text = String(decoding:try JSONEncoder().encode(Shelf(keys:[.init(t)],hint:"")),as:UTF8.self)
        XCTAssertFalse(text.contains("secret")); XCTAssertFalse(text.contains("私人说明")); XCTAssertTrue(text.contains("周报"))
    }
    func testKindsOfToolsHaveTheirOwnSignAndOwnChoiceWins() {
        let kinds = ["AI 服务","科研工具","教学工具","内容生产","开发工具","系统维护","工作流"]
        XCTAssertEqual(Set(kinds.map(Look.symbol(for:))).count,kinds.count)
        var t = Tool(path:"/x/a.command",title:"x",category:"AI 服务"); XCTAssertEqual(Look.symbol(t),Look.symbol(for:"AI 服务"))
        t.keySymbol = "bolt"; XCTAssertEqual(Look.symbol(t),"bolt")
    }
    func testOlderWidgetFilesAreStillRead() throws {
        let old = #"{"hint":"","keys":[{"id":"\#(UUID().uuidString)","title":"周报","symbol":"globe","tile":3}]}"#
        XCTAssertEqual(try JSONDecoder().decode(Shelf.self,from:Data(old.utf8)).keys.first?.title,"周报")
    }
}
