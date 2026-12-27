import XCTest
@testable import HubCore

final class CoreTests: XCTestCase {
    let fm = FileManager.default
    var root: URL!
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at: root) }
    func file(_ name: String, _ text: String = "echo OK") throws -> String {
        let f = root.appendingPathComponent(name)
        try fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(("#!/bin/zsh -f\n" + text + "\n").utf8).write(to: f)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
        return f.path
    }
    func approved(_ path: String) throws -> Tool {
        var tool = Tool(path: path)
        tool.approved[path] = try Script.read(path).digest
        return tool
    }
    func testDiscoveryAndPairing() throws {
        let start = try file("接盘后启动Qwen.command"), stop = try file("拔盘前暂停Qwen.command")
        _ = try file("node_modules/bad.command")
        _ = try file("not-auto.sh")
        _ = try file(".hidden/a.command")
        let other = try file("other/暂停Qwen.command")
        try fm.createSymbolicLink(atPath: root.appendingPathComponent("alias.command").path, withDestinationPath: start)
        let result = CommandFolders().scan(roots: [root.path], excluding: [other])
        XCTAssertEqual(result.tools.count, 1)
        XCTAssertEqual(result.tools.first?.path, start)
        XCTAssertEqual(result.tools.first?.stopPath, stop)
        XCTAssertEqual(result.tools.first?.category, "AI 服务")
        XCTAssertTrue(result.tools[0].matches("qwEN 暂停"))
    }
    func testAmbiguity() throws {
        let paths = try ["启动A","打开后启动A","停止A"].map { try file($0 + ".command") }
        XCTAssertEqual(Suggestions.tools(paths).count, 3)
    }
    func testChangedScriptBlocksBothActions() throws {
        var item = try approved(file("start.command"))
        let stop = try file("stop.command")
        item.stopPath = stop
        item.approved[stop] = try Script.read(stop).digest
        XCTAssertEqual(try Script.verified(item).count, 2)
        _ = try file("stop.command","echo Changed")
        XCTAssertThrowsError(try Script.verified(item))
        XCTAssertThrowsError(try ManagedRunner().start(item,action: .start) { _ in })
        XCTAssertThrowsError(try TerminalBridge.launcher(for: item, action: .stop))
    }
    func testRisks() throws {
        let script = try Script.read(file("demo.command", "# sudo rm -rf\nread x"))
        XCTAssertTrue(script.interactive)
        XCTAssertEqual(script.risks.count, 2)
    }
    func testPersistenceAndRemoval() throws {
        let store = Library(folder: root)
        let item = try approved(file("unique.command"))
        var catalog = Catalog()
        XCTAssertEqual(catalog.insert([item,item]),1)
        XCTAssertEqual(catalog.items[0].approved,[:])
        catalog.remove(item)
        try store.save(catalog)
        var saved = try store.load()
        XCTAssertEqual(saved.insert([item]),0)
        XCTAssertEqual(saved.insert([item],manual:true),1)
        saved.keepLogs = false
        for _ in 0...151 { saved.record(Record(tool: item,action:.start,result:"OK",output:"sensitive")) }
        XCTAssertEqual(saved.history.count,150)
        XCTAssertEqual(saved.history.first?.output,"")
    }
    func testInbox() throws {
        let store = Library(folder: root)
        let path = try file("demo.command")
        var entry = Registration(path: path)
        entry.mode = .terminal
        try store.enqueue(entry)
        let tool = try XCTUnwrap(store.pending().first?.1)
        XCTAssertEqual(tool.mode,.terminal)
        XCTAssertTrue(tool.approved.isEmpty)
        entry.version = 200
        XCTAssertThrowsError(try store.enqueue(entry))
        try Data("{".utf8).write(to: store.inbox.appendingPathComponent("bad.json"))
        XCTAssertEqual(try store.pending().count,1)
    }
    func testWorkingDirectoryAndExitCode() throws {
        let item = try approved(file("中文 空格/try 'test'.command","print ${PWD:t}; print error >&2; exit 7"))
        let done = expectation(description:"done")
        let process = try ManagedRunner().start(item,action:.start) { result in
            XCTAssertEqual(result.status,7)
            XCTAssertEqual(result.output,"中文 空格\nerror\n")
            done.fulfill()
        }
        wait(for:[done],timeout:5)
        XCTAssertFalse(process.isRunning)
    }
    func testLogLimit() throws {
        let item = try approved(file("verbose.command","repeat 5000 do echo 1234567890; done"))
        let done = expectation(description:"done")
        _ = try ManagedRunner().start(item,action:.start) { result in
            XCTAssertEqual(result.status,0)
            XCTAssertEqual(result.output.count,32768)
            done.fulfill()
        }
        wait(for:[done],timeout:5)
    }
    func testQuotedTerminalLauncher() throws {
        let item = try approved(file("dir's/with $quotes'.command","echo safe > proof"))
        let wrapper = try TerminalBridge.launcher(for: item,action:.start)
        let p = Process()
        p.executableURL = wrapper
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus,0)
        XCTAssertFalse(fm.fileExists(atPath:wrapper.path))
        XCTAssertTrue(fm.fileExists(atPath:root.appendingPathComponent("dir's/proof").path))
    }
}
