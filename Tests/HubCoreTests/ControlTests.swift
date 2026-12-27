import Foundation
import XCTest
@testable import HubCore

final class ControlTests: XCTestCase {
    func testOneActionAtATime() {
        var item = Tool(path:"/tmp/start.command",stopPath:"/tmp/暂停.command",port:8111)
        func intent(_ active: Bool, busy: Bool = false) -> ControlIntent {
            .resolve(item,active:active,managed:false,terminal:false,stopping:busy)
        }
        XCTAssertEqual(intent(false),.start)
        XCTAssertEqual(intent(true),.pause)
        XCTAssertEqual(intent(true,busy:true),.wait)
        item.stopPath = nil
        XCTAssertEqual(intent(true),.guidance)
        item.stopIdentity = StopIdentity(programs:["Python"],arguments:["example.py"])
        XCTAssertEqual(intent(true),.stop)
        var library = Catalog()
        library.insert([item])
        XCTAssertNil(library.items.first?.stopIdentity)
    }
    func testIdentityRejectsDifferentArguments() {
        let identity = StopIdentity(programs:["Python"],arguments:["app.py serve"])
        XCTAssertTrue(identity.matches("/opt/Frameworks/Python app.py serve"))
        XCTAssertFalse(identity.matches("/opt/Python app.py serve --other"))
        XCTAssertFalse(identity.matches("/opt/Python another.py serve"))
        XCTAssertFalse(identity.matches("/opt/NotPython app.py serve"))
        XCTAssertFalse(identity.matches("/opt/Python app.py serve",parent:true))
    }
    func testStopOnlyOurTemporaryServer() throws { try stopTemporary(ignoreInterrupt:false) }
    func testDetachedServerIgnoringControlC() throws { try stopTemporary(ignoreInterrupt:true) }
    private func stopTemporary(ignoreInterrupt: Bool) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let source = """
        import signal, socket, time, sys
        signal.signal(signal.SIGTERM, lambda *args: sys.exit(0))
        signal.signal(signal.SIGINT, \(ignoreInterrupt ? "signal.SIG_IGN" : "lambda *args: sys.exit(0)"))
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            s.listen(5)
            print(s.getsockname()[1],flush=True)
            time.sleep(12)
        """
        try source.write(to:root.appendingPathComponent("sample.py"),atomically:true,encoding:.utf8)
        let p = Process(),pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        p.currentDirectoryURL = root
        p.arguments = ["sample.py","serve"]
        p.standardOutput = pipe
        try p.run()
        defer { if p.isRunning { p.terminate() } }
        let port = try XCTUnwrap(UInt16(String(decoding:pipe.fileHandleForReading.availableData,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)))
        var tool = Tool(path:root.appendingPathComponent("test.command").path,port:port)
        XCTAssertThrowsError(try VerifiedService.inspect(tool))
        tool.stopIdentity = StopIdentity(programs:["Python","python3"],arguments:["sample.py serve"])
        let proof = try VerifiedService.inspect(tool)
        guard proof.pid == p.processIdentifier else { XCTFail("Unexpected test listener"); return }
        XCTAssertEqual(try proof.exitSignal(),ignoreInterrupt ? SIGTERM : SIGINT)
        var foreign = tool
        foreign.path = root.deletingLastPathComponent().appendingPathComponent("test.command").path
        XCTAssertThrowsError(try proof.interrupt(foreign))
        XCTAssertTrue(p.isRunning)
        try proof.interrupt(tool)
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus,0)
        XCTAssertFalse(LocalPort().check(port:port))
    }
}
