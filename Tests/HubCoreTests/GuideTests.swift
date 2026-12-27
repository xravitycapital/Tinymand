import XCTest
@testable import HubCore

final class GuideTests: XCTestCase {
    private func tool(_ path:String,_ title:String) -> Tool { Tool(path:path,title:title,category:"其他",mode:.terminal) }

    func testPickPrefersUsedToolsAndSpreadsFolders() {
        var c = Catalog()
        c.insert((1...5).map { tool("/a/\($0).command","A\($0)") } + [tool("/b/x.command","X"),tool("/c/y.command","Y")])
        let used = c.items[4]
        c.markUsed(used,.start); c.markUsed(used,.start)
        let picked = Starter.pick(c,facts:[:])
        XCTAssertEqual(picked.count,6)
        XCTAssertEqual(picked.first,used.id)
        let titles = picked.compactMap { id in c.items.first { $0.id == id }?.title }
        XCTAssertEqual(titles,["A5","A1","X","Y","A2","A3"])
    }
    func testPickSkipsOneOffAndUnavailableTools() {
        var c = Catalog()
        c.insert([tool("/a/安装依赖.command","依赖"),tool("/a/clean-cache.command","缓存"),tool("/a/latest.command","latest"),
                  tool("/a/gone.command","Gone"),tool("/a/locked.command","Locked"),tool("/a/ok.command","OK"),tool("/a/old.command","Old")])
        c.items[6].archivedAt = Date()
        var gone = ToolFacts(); gone.missing = true
        var locked = ToolFacts(); locked.assessment = ModeAssessment(.unknown,.permission)
        let picked = Starter.pick(c,facts:[c.items[3].id:gone,c.items[4].id:locked])
        XCTAssertEqual(Set(picked),[c.items[2].id,c.items[5].id])
    }
    func testPinKeepsOrderTrustAndMode() {
        var c = Catalog()
        c.insert([tool("/a/1.command","1"),tool("/a/2.command","2"),tool("/a/3.command","3")])
        XCTAssertEqual(c.pin([c.items[2].id]),1)
        XCTAssertEqual(c.pin([c.items[0].id,c.items[2].id,UUID()]),1)
        XCTAssertEqual(c.pinned.map(\.title),["3","1"])
        XCTAssertTrue(c.items.allSatisfy { $0.approved.isEmpty && $0.mode == .terminal })
    }
    func testOneTipAtATime() {
        var c = Catalog()
        XCTAssertNil(Tip.next(c,facts:[:],quiet:0,untidy:0))
        c.insert([tool("/a/1.command","1")])
        XCTAssertEqual(Tip.next(c,facts:[:],quiet:2,untidy:3),.fillPad(1))
        XCTAssertEqual(Tip.next(c,facts:[:],quiet:2,untidy:3,dismissed:["fillPad"]),.skipTerminal(2))
        c.pin([c.items[0].id])
        XCTAssertEqual(Tip.next(c,facts:[:],quiet:0,untidy:3),.tidy(3))
        XCTAssertNil(Tip.next(c,facts:[:],quiet:0,untidy:3,dismissed:["tidy"]))
    }
}
