import Foundation
import XCTest
@testable import HubCore

final class ModeTests:XCTestCase {
    let fm = FileManager.default
    var root:URL!
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }
    func sample(_ source:String,executable:Bool = true, shell:String = "/bin/bash") throws -> String {
        let file = root.appendingPathComponent(UUID().uuidString + ".command")
        try Data(("#!" + shell + "\n" + source + "\n").utf8).write(to:file)
        try fm.setAttributes([.posixPermissions:executable ? 0o700 : 0o600],ofItemAtPath:file.path)
        return file.path
    }
    let prompt = #"read -r -p "项目简称（例如 社科基金申报）： " NAME"#
    func testFormReadsOneLineWithoutChangingPermissionsOrSavingInput() throws {
        let path = try sample(prompt + "\n" + #"mkdir -- "$NAME" && echo "$NAME""#,executable:false)
        let script = try Script.read(path)
        let a = ModeAssessment.inspect([path])
        XCTAssertEqual(a.kind,.inputForm)
        XCTAssertTrue(try XCTUnwrap(a.prompt).project)
        var item = try Registration(path:path).tool()
        XCTAssertEqual(item.mode,.terminal)
        item.approved[path] = script.digest
        XCTAssertThrowsError(try Script.verified(item))
        item.mode = .form
        XCTAssertFalse(item.canBeStep)
        XCTAssertThrowsError(try ManagedRunner().start(item,action:.start) { _ in })
        XCTAssertThrowsError(try ManagedRunner().start(item,action:.start,input:"../bad") { _ in })
        XCTAssertThrowsError(try TerminalBridge.launcher(for:item,action:.start))
        let done = expectation(description:"stdin")
        let process = try ManagedRunner().start(item,action:.start,input:"示例项目 2026") { output in
            XCTAssertEqual(output.status,0)
            XCTAssertEqual(output.output,"")
            done.fulfill()
        }
        wait(for:[done],timeout:6)
        XCTAssertFalse(process.isRunning)
        XCTAssertTrue(fm.fileExists(atPath:root.appendingPathComponent("示例项目 2026").path))
        XCTAssertFalse(fm.isExecutableFile(atPath:path))
        XCTAssertEqual(try Script.read(path).digest,script.digest)
    }
    func testNoSecretOrComplexPrompts() throws {
        for body in [prompt+"\nread second",prompt+"\nsudo echo test",prompt+"\neval \"$NAME\"",prompt+"\nclaude",
                     "read -s -p \"Password\" PASSWORD", "read -r -p \"项目名称和验证码\" NAME",
                     "read -r -p \"Name\" SECRET","read -r -p \"Name\" NAME < /dev/tty","while read x; do echo $x; done"] {
            let p = try sample(body)
            XCTAssertEqual(ModeAdvice.analyze([p]),.useTerminal,body)
            var req = Registration(path:p)
            req.mode = .form
            XCTAssertThrowsError(try req.tool())
        }
    }
    func testConservativeValidation() throws {
        let spec = try XCTUnwrap(ModeAssessment.inspect([sample(prompt)]).prompt)
        for text in ["", "  ","abc/def","..","a..b","a\nb","a\\b","a&b","a;touch x","a$(id)","a\u{202e}x",String(repeating:"a",count:65)] {
            XCTAssertThrowsError(try spec.validate(text))
        }
        XCTAssertEqual(try spec.validate(" 项目 01（实验） "),"项目 01（实验）")
        XCTAssertEqual(try ModeAssessment.inspect([sample(#"read -r "NAME?名称：""#,shell:"/bin/zsh")]).kind,.inputForm)
    }
    func testFalsePositiveAndGuardedRead() throws {
        let echo = try sample("print '启动 Claude 浏览器'\nopen notes.txt")
        XCTAssertEqual(ModeAdvice.analyze([echo]),.canRunQuietly)
        let gated = try sample("read -r x <<< \"hello\"\nif [[ -t 0 && -t 1 ]]; then read -r '?按回车关闭。'; fi",shell:"/bin/zsh")
        XCTAssertEqual(ModeAdvice.analyze([gated]),.canRunQuietly)
        let interactive = try sample("read -r x\nopen notes.txt")
        XCTAssertEqual(ModeAdvice.analyze([interactive]),.useTerminal)
        XCTAssertEqual(try ModeAdvice.analyze([sample("exec python3 app.py --open")]),.canRunQuietly)
    }
    func testTrialEligibilityAndFailedAttemptKeepTerminal() throws {
        let path = try sample("echo x >> attempts; exit 7")
        var t = Tool(path:path,mode:.terminal)
        let s = try Script.read(path)
        XCTAssertTrue(t.mayTryBackground([s]))
        XCTAssertThrowsError(try ManagedRunner().start(t,action:.start) { _ in })
        t.approved[path] = s.digest
        let done = expectation(description:"single attempt")
        _ = try ManagedRunner().start(t,action:.start,input:nil) { result in
            XCTAssertEqual(result.status,7)
            done.fulfill()
        }
        wait(for:[done],timeout:6)
        XCTAssertEqual(t.mode,.terminal)
        XCTAssertEqual(try String(contentsOf:root.appendingPathComponent("attempts"),encoding:.utf8),"x\n")
        t.port = 8999
        XCTAssertFalse(t.mayTryBackground([s]))
    }
    func testChangedFormCannotBypassReview() throws {
        let path = try sample(prompt,executable:false)
        var t = Tool(path:path,mode:.form)
        t.approved[path] = try Script.read(path).digest
        try Data(("#!/bin/bash\n"+prompt+"\necho changed").utf8).write(to:URL(fileURLWithPath:path))
        XCTAssertThrowsError(try ManagedRunner().start(t,action:.start,input:"Demo") { _ in })
    }
}
