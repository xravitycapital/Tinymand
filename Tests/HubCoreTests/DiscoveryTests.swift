import XCTest
import Foundation
@testable import HubCore

final class DiscoveryTests: XCTestCase {
    let fm = FileManager.default
    var root: URL!
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }
    @discardableResult func script(_ name:String,_ body:String) throws -> String {
        let url = root.appendingPathComponent(name)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(("#!/bin/zsh -f\n" + body + "\n").utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        return url.path
    }
    func testScanOnceOnCleanInstall() throws {
        let l = Library(folder:root)
        XCTAssertTrue(l.needsInitialDiscovery)
        try l.save(Catalog())
        XCTAssertFalse(l.needsInitialDiscovery)
        let restored = try l.load()
        XCTAssertTrue(restored.items.isEmpty)
    }
    func testColdDiscoveryIsConservative() throws {
        let name = try script("项目/启动书架.command","exec python3 hub.py serve")
        let other = try script("Work/文档.command","touch never-run")
        for f in ["node_modules/test.command",".hidden/abc.command","Example.app/test.command","Example.sh","build/ignored.command"] {
            try script(f,"echo skip")
        }
        try fm.createSymbolicLink(atPath:root.appendingPathComponent("link.command").path,withDestinationPath:name)
        let result = DiskSweep().discover(roots:[root,root],excluding:[root.appendingPathComponent("build/ignored.command").path])
        XCTAssertEqual(Set(result.paths),[name,other])
        let tools = Suggestions.tools(result.paths)
        XCTAssertEqual(tools.count,2)
        XCTAssertTrue(tools.allSatisfy { $0.mode == .terminal && $0.approved.isEmpty })
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("Work/never-run").path))
        XCTAssertEqual(try Registration(path:name).tool().mode,.terminal)
        var explicit = Registration(path:name)
        explicit.mode = .managed
        XCTAssertEqual(try explicit.tool().mode,.managed)
        XCTAssertEqual(DiskSweep().discover(roots:[root],excluding:[],cancelled:{true}).stopped,true)
    }
    func testOptionalBackgroundRequiresPositiveEvidence() throws {
        let a = try script("server.command","exec python3 hub.py serve")
        let b = try script("prompt.command","read answer\nopen notes.txt")
        let c = try script("plain.command","echo OK")
        let d = try script("stdin.command","exec /usr/local/bin/claude --model example")
        XCTAssertEqual(ModeAdvice.analyze([a]),.canRunQuietly)
        XCTAssertEqual(ModeAdvice.analyze([b]),.useTerminal)
        XCTAssertEqual(ModeAdvice.analyze([a,b]),.useTerminal)
        XCTAssertEqual(ModeAdvice.analyze([c]),.unknown)
        XCTAssertEqual(ModeAdvice.analyze([d]),.useTerminal)
        XCTAssertEqual(ModeAdvice.analyze([a+"missing"]),.unknown)
    }
    func testLocalWebServiceWithoutTerminal() throws {
        let source = """
        import sys, socket, os, pathlib, time
        assert not any(s.isatty() for s in [sys.stdin,sys.stdout,sys.stderr])
        with socket.socket() as s:
            s.bind(("127.0.0.1",0))
            s.listen(1)
            s.settimeout(5)
            pathlib.Path("ready").write_text(str(s.getsockname()[1]))
            c,_=s.accept()
            c.close()
            print("no terminal")
        """
        try source.write(to:root.appendingPathComponent("hub.py"),atomically:true,encoding:.utf8)
        let path = try script("打开中枢.command","cd \"$(dirname \"$0\")\"\nexec python3 hub.py serve")
        var item = try Registration(path:path).tool()
        item.mode = .managed
        item.approved[path] = try Script.read(path).digest
        let done = expectation(description:"no terminal")
        let p = try ManagedRunner().start(item,action:.start) { result in
            XCTAssertEqual(result.status,0)
            XCTAssertTrue(result.output.contains("no terminal"))
            done.fulfill()
        }
        defer { if p.isRunning { p.terminate() } }
        let ready = root.appendingPathComponent("ready")
        var port: UInt16?
        for _ in 0..<120 where port == nil {
            if let s = try? String(contentsOf:ready,encoding:.utf8) { port = UInt16(s) }
            Thread.sleep(forTimeInterval:0.025)
        }
        XCTAssertTrue(LocalPort().check(port:try XCTUnwrap(port)))
        wait(for:[done],timeout:6)
    }
}
