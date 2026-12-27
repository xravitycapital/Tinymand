import Foundation
import XCTest
import Darwin
@testable import HubCore

final class GuardTests: XCTestCase {
    let fm = FileManager.default
    var root: URL!
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root, withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }
    func newFile(_ name: String, _ text: String) throws -> String {
        let url = root.appendingPathComponent(name)
        try Data(("#!/bin/zsh -f\n" + text + "\n").utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        return url.path
    }
    func testOnlyConfiguredStopRuns() throws {
        let start = try newFile("start.command","echo unexpected > started")
        let stop = try newFile("stop.command","echo stopped")
        var tool = Tool(path:start,stopPath:stop)
        for path in tool.files { tool.approved[path] = try Script.read(path).digest }
        let done = expectation(description:"stop")
        _ = try ManagedRunner().start(tool,action:.stop) { result in
            XCTAssertEqual(result.output,"stopped\n")
            XCTAssertEqual(result.status,0)
            done.fulfill()
        }
        wait(for:[done],timeout:5)
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("started").path))
    }
    func testTrustDoesNotFollowMovesOrPermissionLoss() throws {
        let first = try newFile("first.command","echo a")
        let second = try newFile("second.command","echo a")
        var t = Tool(path:first)
        t.approved[first] = try Script.read(first).digest
        t.path = second
        XCTAssertThrowsError(try Script.verified(t))
        t.path = first
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:first)
        XCTAssertThrowsError(try Script.verified(t))
        let link = root.appendingPathComponent("link.command")
        try fm.createSymbolicLink(atPath:link.path,withDestinationPath:second)
        XCTAssertThrowsError(try Script.read(link.path))
    }
    func testIncomingCannotGrantTrust() throws {
        let store = Library(folder:root)
        let path = try newFile("sample.command","echo ignored > proof")
        try fm.createDirectory(at:store.inbox,withIntermediateDirectories:true)
        let payload: [String:Any] = ["version":1,"path":path,"approved":[path:try Script.read(path).digest],"run":true]
        try JSONSerialization.data(withJSONObject:payload).write(to:store.inbox.appendingPathComponent("first.json"))
        let item = try XCTUnwrap(store.pending().first?.1)
        XCTAssertThrowsError(try Script.verified(item))
        XCTAssertTrue(item.approved.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("proof").path))
    }
    func testInvalidCatalogNotOverwritten() throws {
        let library = Library(folder:root)
        let damaged = Data("not-json".utf8)
        try damaged.write(to:library.catalog)
        XCTAssertThrowsError(try library.load())
        XCTAssertEqual(try Data(contentsOf:library.catalog),damaged)
    }
    func testLoopbackListener() throws {
        let fd = socket(AF_INET,SOCK_STREAM,0)
        guard fd >= 0 else { XCTFail("socket"); return }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to:&addr) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
                Darwin.bind(fd,$0,size) == 0 && getsockname(fd,$0,&size) == 0
            }
        }
        guard bound else { XCTFail("bind failed: " + String(cString:strerror(errno))); return }
        let port = UInt16(bigEndian:addr.sin_port)
        XCTAssertFalse(LocalPort().check(port:port))
        XCTAssertEqual(listen(fd,1),0)
        XCTAssertTrue(LocalPort().check(port:port))
    }
}

extension GuardTests {
    func testTerminalExitReceipt() throws {
        let file = try newFile("receipt.command","exit 9")
        var item = Tool(path:file,mode:.terminal)
        item.approved[file] = try Script.read(file).digest
        let receipt = root.appendingPathComponent("receipt")
        let launcher = try TerminalBridge.launcher(for:item,action:.start,receipt:receipt)
        let p = Process()
        p.executableURL = launcher
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus,9)
        XCTAssertEqual(try String(contentsOf:receipt,encoding:.utf8),"exit 9\n")
    }
    func testLiveStateIsSeparateFromTrustAndHistory() {
        var t = Tool(path:"/tmp/example.command")
        func state(_ online: Bool?, _ last: HubCore.Record? = nil) -> Live {
            Live.resolve(item:t, executing:false, terminal:false, listening:online,last:last)
        }
        XCTAssertEqual(state(nil),.idle)
        let ok = HubCore.Record(tool:t,action:.start,result:"执行成功")
        XCTAssertEqual(state(nil,ok),.success)
        XCTAssertEqual(state(nil,HubCore.Record(tool:t,action:.start,result:"已交给终端")),.unknown)
        t.stopPath = "/tmp/stop.command"
        XCTAssertEqual(state(nil,ok),.unknown)
        t.port = 9876
        XCTAssertEqual(state(false,ok),.offline)
        XCTAssertEqual(state(nil),.unprobed)
        XCTAssertEqual(state(true),.listening)
        XCTAssertFalse(state(false,ok).active)
        XCTAssertTrue(state(true).active)
    }
    func testKeyOrderIsDurable() throws {
        var library = Catalog()
        for i in 0..<8 {
            var item = Tool(path:"/tmp/\(i).command")
            item.position = i
            item.favorite = true
            library.items.append(item)
        }
        let key = library.pinned[5]
        library.move(key,by:1)
        let restored = try JSONDecoder().decode(Catalog.self,from:JSONEncoder().encode(library))
        XCTAssertEqual(restored.pinned[6].id,key.id)
    }
}

extension GuardTests {
    func testConversationMetadataIsSeparatePerFile() throws {
        let start = try newFile("on.command","true")
        let stop = try newFile("off.command","true")
        let source = Conversation(client:.codex,title:"开机测试",thread:UUID().uuidString)
        var request = Registration(path:start)
        request.stop = stop
        request.origin = source
        var t = try request.tool()
        XCTAssertEqual(t.origins?[stop],source)
        XCTAssertEqual(t.origins?[start]?.url?.scheme,"codex")
        XCTAssertTrue(t.matches("开机测试"))
        t.link(Conversation(client:.claude,title:"关机",thread:UUID().uuidString),to:stop)
        XCTAssertNil(t.origins?[stop]?.url)
        XCTAssertEqual(t.origins?[start],source)
        XCTAssertTrue(t.approved.isEmpty)
        XCTAssertNotNil(FileInfo(start).created)
        XCTAssertNotNil(FileInfo(stop).modified)
        request.origin = Conversation(thread:"file:///tmp/test")
        XCTAssertThrowsError(try request.tool())
    }
    func testExtensionlessIsOptInAndShellOnly() throws {
        let path = try newFile("shell-runner","true")
        XCTAssertEqual(try Registration(path:path).tool().mode,.terminal)
        XCTAssertTrue(CommandFolders().scan(roots:[root.path],excluding:[]).tools.isEmpty)
        try Data("just some text".utf8).write(to:URL(fileURLWithPath:path))
        XCTAssertThrowsError(try Script.read(path))
    }
}
