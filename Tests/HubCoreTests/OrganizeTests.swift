import XCTest
@testable import HubCore

final class OrganizeTests: XCTestCase {
    func testLegacyStopDoesNotCountConfirmation() throws {
        var d = Catalog()
        let tool = Tool(path:"/tmp/start.command")
        d.insert([tool])
        for text in ["已请求关闭","尚未确认关闭，请刷新状态或查看运行历史。","已请求关闭","已关闭"] {
            d.record(Record(tool:tool,action:.stop,result:text))
        }
        d.initializeCounts()
        d.initializeCounts()
        XCTAssertEqual(d.usage(tool).stops,2)
        for _ in 0..<180 {
            d.markUsed(tool,.start)
            d.record(Record(tool:tool,action:.start,result:"执行成功"))
        }
        XCTAssertEqual(d.history.count,150)
        d.history = []
        let fresh = try JSONDecoder().decode(Catalog.self,from:JSONEncoder().encode(d))
        XCTAssertEqual(fresh.usage(tool).total,182)
        XCTAssertEqual(fresh.usage(tool).starts,180)
        XCTAssertNotNil(fresh.usage(tool).last)
    }
    func testOldFileDoesNotProveInactivity() {
        var f = ToolFacts(), u = Usage()
        let now = Date()
        f.created = now.addingTimeInterval(-100*86400)
        XCTAssertEqual(f.suggestion(usage:u,protected:false),.old)
        XCTAssertNil(f.suggestion(usage:u,protected:true))
        f.systemDate = now.addingTimeInterval(-95*86400)
        XCTAssertEqual(f.suggestion(usage:u,protected:false),.inactive)
        u.add(.stop,at:now)
        XCTAssertNil(f.suggestion(usage:u,protected:false))
        XCTAssertEqual(f.last(u),now)
        f.missing = true
        XCTAssertEqual(f.suggestion(usage:u,protected:false),.missing)
    }
    func testSameContentInTwoProjectsIsNotOneTool() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let tools = try ["a/open.command","a/alias.command","b/open.command"].map { rel in
            let file = root.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data("#!/bin/sh\necho Hello".utf8).write(to:file)
            return Tool(path:file.path)
        }
        var a = tools[0]
        a.favorite = true
        let f = ToolFacts.collect([a,tools[1],tools[2]])
        XCTAssertNil(f[a.id]?.sameFolder)
        XCTAssertEqual(f[tools[1].id]?.sameFolder,a.path)
        XCTAssertNil(f[tools[2].id]?.sameFolder)
        XCTAssertEqual(f[tools[2].id]?.otherCopies,2)
    }
    func testNameFormattingAndAliases() {
        XCTAssertEqual(DisplayNames.cleaned(" 启动Demo服务.command "),"Demo 服务")
        XCTAssertEqual(DisplayNames.cleaned("打开日报"),"日报")
        XCTAssertEqual(DisplayNames.cleaned("停止检查"),"停止检查")
        XCTAssertEqual(DisplayNames.cleaned("XC · 编辑台"),"XC · 编辑台")
        var a = Tool(path:"/a/test.command",title:"新名字")
        a.formerTitle = "旧工具名"
        XCTAssertTrue(a.matches("旧工具名"))
        let b = Tool(path:"/b/tool.command",title:"新名字")
        let proposal = DisplayNames.suggestions([a,b])
        XCTAssertNotEqual(proposal[a.id],proposal[b.id])
    }
    func testArchivePreservesDataAndPinOrder() throws {
        var d = Catalog(), t = Tool(path:"/test/demo.command")
        t.favorite = true; t.position = 0
        d.insert([t])
        d.markUsed(t,.start)
        d.items[0].archivedAt = Date()
        XCTAssertTrue(d.pinned.isEmpty)
        XCTAssertEqual(d.insert([t]),0)
        let encoded = try JSONEncoder().encode(d)
        var restored = try JSONDecoder().decode(Catalog.self,from:encoded)
        restored.items[0].archivedAt = nil
        XCTAssertEqual(restored.pinned.first?.id,t.id)
        XCTAssertEqual(restored.usage(t).total,1)
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(Layout(restored)),as:UTF8.self).contains("counts"))
    }
}
