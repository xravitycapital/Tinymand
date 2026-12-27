import XCTest
import Darwin
@testable import HubCore

/// Work that is skipped must never hide a real change.
final class SpeedTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("TinymandSpeed-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:root) }
    private func write(_ body: String,_ name: String = "a.command") throws -> String {
        let path = root.appendingPathComponent(name).path
        try Data(("#!/bin/bash\n" + body + "\n").utf8).write(to:URL(fileURLWithPath:path))
        chmod(path,0o755)
        return path
    }
    private func confirmed(_ path: String) throws -> Tool {
        var t = Tool(path:path); t.approved = [path:try Script.read(path).digest]; return t
    }
    func testUnchangedFileIsReadOnce() throws {
        let tool = try confirmed(write("echo a")), memory = FileMemory()
        for _ in 0..<20 { XCTAssertTrue(memory.isTrusted(tool)) }
        XCTAssertEqual(memory.reads,1)
        memory.forget(); XCTAssertTrue(memory.isTrusted(tool)); XCTAssertEqual(memory.reads,2)
    }
    func testEveryKindOfChangeIsNoticed() throws {
        let path = try write("echo a"), tool = try confirmed(path), memory = FileMemory()
        XCTAssertTrue(memory.isTrusted(tool))
        // Same length, and the old modification time put back.
        var before = stat(); lstat(path,&before)
        let handle = try FileHandle(forWritingTo:URL(fileURLWithPath:path)); try handle.write(contentsOf:Data("#!/bin/bash\necho b\n".utf8)); try handle.close()
        var times = [before.st_atimespec,before.st_mtimespec]; utimensat(AT_FDCWD,path,&times,0)
        XCTAssertFalse(memory.isTrusted(tool))
        _ = try write("echo a"); XCTAssertTrue(memory.isTrusted(tool))
        chmod(path,0o644); XCTAssertFalse(memory.isTrusted(tool))
        chmod(path,0o755); XCTAssertTrue(memory.isTrusted(tool))
        var other = tool; other.approved = [:]; XCTAssertFalse(memory.isTrusted(other))
        XCTAssertTrue(memory.isTrusted(tool))
        // A link to an identical file is not the file that was confirmed.
        let copy = try write("echo a","b.command")
        try FileManager.default.removeItem(atPath:path)
        XCTAssertFalse(memory.isTrusted(tool))
        try FileManager.default.createSymbolicLink(atPath:path,withDestinationPath:copy)
        XCTAssertFalse(memory.isTrusted(tool))
    }
    func testRememberedFactsMatchFreshOnes() throws {
        let a = Tool(path:try write("open x.html","one/a.command".replacingOccurrences(of:"/",with:"-"))), b = Tool(path:try write("open x.html","b.command")), memory = FileMemory()
        let first = ToolFacts.collect([a,b],memory:memory)
        XCTAssertEqual(first,ToolFacts.collect([a,b]))
        let reads = memory.reads
        XCTAssertEqual(ToolFacts.collect([a,b],memory:memory),first); XCTAssertEqual(memory.reads,reads)
        XCTAssertEqual(first[b.id]?.advice,.canRunQuietly)
        _ = try write("claude","b.command")
        let later = ToolFacts.collect([a,b],memory:memory)
        XCTAssertEqual(later[b.id]?.advice,.useTerminal); XCTAssertEqual(later,ToolFacts.collect([a,b]))
    }
    func testHiddenCharactersDoNotHideWarnings() throws {
        for text in ["sudo\u{200B} x","su\u{200B}do x","su\u{00AD}do x","sudo\u{0301} x"] {
            XCTAssertTrue(try Script.read(write(text)).risks.contains("提权"),text.debugDescription)
        }
    }
    func testPlainShellFileWithoutExtension() throws {
        XCTAssertNoThrow(try Script.read(write("echo a","tool")))
        let path = root.appendingPathComponent("note").path
        try Data("hello\n".utf8).write(to:URL(fileURLWithPath:path)); XCTAssertThrowsError(try Script.read(path))
    }
    /// Serves one canned answer per connection on a loopback port that only this test uses.
    private func serve(_ answer: String?,_ work: (UInt16) async -> Void) async {
        let fd = socket(AF_INET,SOCK_STREAM,0)
        var a = sockaddr_in(); a.sin_len = 16; a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(16)
        _ = withUnsafeMutablePointer(to:&a) { $0.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.bind(fd,$0,16); listen(fd,8); return getsockname(fd,$0,&length) } }
        let server = Thread {
            while true {
                let client = accept(fd,nil,nil); if client < 0 { return }
                var on: Int32 = 1; setsockopt(client,SOL_SOCKET,SO_NOSIGPIPE,&on,4)
                var buffer = [UInt8](repeating:0,count:2048)
                if Darwin.read(client,&buffer,2048) > 0 {
                    if let answer { _ = answer.withCString { Darwin.write(client,$0,answer.utf8.count) } } else { sleep(3) }
                }
                close(client)
            }
        }
        server.start()
        await work(UInt16(bigEndian:a.sin_port))
        shutdown(fd,SHUT_RDWR); close(fd)
    }
    func testLocalPageAnswers() async {
        let cases: [(String?,Int?)] = [("HTTP/1.1 204 No Content\r\n\r\n",204),("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\n\r\n",200),
                                       ("HTTP/1.0 401\r\nWWW-Authenticate: Basic\r\n\r\n",401),("SSH-2.0-x\r\n",nil),("",nil),(nil,nil)]
        for (answer,expected) in cases {
            await serve(answer) { port in
                let start = Date(), report = await ServiceMonitor().inspect(port:port,monitor:Monitor(httpPath:"/health"))
                XCTAssertEqual(report.status,expected,answer ?? "silent"); XCTAssertEqual(report.live,(200...299).contains(expected ?? 0) ? .ready : .degraded)
                XCTAssertLessThan(Date().timeIntervalSince(start),2.6)
            }
        }
    }
    func testManyChecksDoNotPileUp() async {
        await serve("HTTP/1.1 200 OK\r\n\r\n") { port in
            func files() -> Int { (0..<Int32(1024)).filter { fcntl($0,F_GETFD) != -1 }.count }
            let before = files()
            var missed = 0
            for _ in 0..<300 { if await ServiceMonitor().inspect(port:port,monitor:Monitor(httpPath:"/")).status != 200 { missed += 1 } }
            // A very busy Mac can pass the time limit now and then. This test is about leftovers.
            XCTAssertLessThan(missed,4)
            XCTAssertLessThan(files(),before + 5)
        }
    }
}
