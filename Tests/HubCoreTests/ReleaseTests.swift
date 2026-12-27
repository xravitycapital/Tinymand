import Foundation
import XCTest
import Darwin
@testable import HubCore

final class ReleaseTests: XCTestCase {
    var root: URL!
    let fm = FileManager.default
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }
    func make(_ name: String = "test.command", executable: Bool = true) throws -> String {
        let url = root.appendingPathComponent(name)
        try Data("#!/bin/sh\necho ready\n".utf8).write(to:url)
        if executable { try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path) }
        return url.path
    }
    func testProbeInput() throws {
        try Monitor(label:"app.example.user-1",httpPath:"/v1/health").validate(port:80)
        for label in ["/system/root","-x","bad label","foo\n","foo|bar"] {
            XCTAssertThrowsError(try Monitor(label:label).validate(port:nil))
        }
        for path in ["http://localhost:8080","//example.org","/../private","/x?token=0","/a\r\n","/%2e%2e"] {
            XCTAssertThrowsError(try Monitor(httpPath:path).validate(port:80))
        }
        XCTAssertThrowsError(try Monitor(httpPath:"/").validate(port:nil))
        XCTAssertThrowsError(try Monitor(httpPath:"/").validate(port:0))
    }
    func testLaunchdAndResolution() {
        XCTAssertEqual(JobState.parse("job = {\n state = running\n}",code:0),.running)
        XCTAssertEqual(JobState.parse("state = not running",code:0),.waiting)
        XCTAssertEqual(JobState.parse("Could not find service",code:113),.missing)
        XCTAssertEqual(JobState.parse("permission denied",code:1),.unknown)
        XCTAssertEqual(Observation(listening:true,job:.running,status:204,requestedHTTP:true).live,.ready)
        XCTAssertEqual(Observation(listening:true,job:.missing).live,.degraded)
        XCTAssertEqual(Observation(listening:false,job:.running).live,.degraded)
        XCTAssertEqual(Observation(job:.running).live,.process)
        XCTAssertEqual(Observation(job:.waiting).live,.waiting)
    }
    func testLoopbackHTTP() async throws {
        for code in [200,302,503] {
            let fd = socket(AF_INET,SOCK_STREAM,0)
            defer { close(fd) }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let ok = withUnsafeMutablePointer(to:&address) {
                $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
                    Darwin.bind(fd,$0,size) == 0 && getsockname(fd,$0,&size) == 0 && listen(fd,4) == 0
                }
            }
            guard ok else { XCTFail("loopback"); return }
            let port = UInt16(bigEndian:address.sin_port)
            DispatchQueue.global().async {
                for _ in 0..<2 {
                    var p = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
                    guard poll(&p,1,3000) > 0 else { return }
                    let client = accept(fd,nil,nil)
                    if client < 0 { return }
                    defer { close(client) }
                    var buffer = [UInt8](repeating:0,count:4096)
                    let n = Darwin.read(client,&buffer,buffer.count)
                    if n > 0 {
                        let header = "HTTP/1.1 \(code) Test\r\nLocation: http://127.0.0.1:\(port)/other\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                        _ = header.withCString { Darwin.write(client,$0,header.utf8.count) }
                    }
                }
            }
            let report = await ServiceMonitor().inspect(port:port,monitor:Monitor(httpPath:"/health"))
            XCTAssertEqual(report.status,code)
            XCTAssertEqual(report.live,code == 200 ? .ready : .degraded)
        }
    }
    func testDocumentsAndApplication() throws {
        let path = try make("readme.txt",executable:false)
        var doc = try Tool.openTarget(path,kind:.document)
        XCTAssertThrowsError(try doc.validateTrust())
        doc.approved[path] = try doc.fingerprint()
        try doc.validateTrust()
        XCTAssertThrowsError(try Script.verified(doc))
        XCTAssertThrowsError(try Tool.openTarget(make(),kind:.document))
        XCTAssertThrowsError(try Tool.openTarget(path,kind:.application))
        _ = try Tool.openTarget("/System/Applications/Calculator.app",kind:.application)
        _ = try Tool.openTarget(root.path,kind:.document)
        try fm.moveItem(atPath:path,toPath:path+".old")
        _ = try make("readme.txt",executable:false)
        XCTAssertThrowsError(try doc.validateTrust())
    }
    func testWorkflowInvalidation() throws {
        var catalog = Catalog()
        let file = try make()
        let tool = Tool(path:file)
        let wf = Tool.workflow("Tasks",steps:[tool.id],category:"Tests")
        catalog.insert([tool,wf])
        XCTAssertThrowsError(try catalog.reviewToken(for:wf))
        catalog.items[0].approved[file] = try Script.read(file).digest
        let before = try catalog.reviewToken(for:wf)
        try Data("#!/bin/sh\nexit 4\n".utf8).write(to:URL(fileURLWithPath:file))
        XCTAssertThrowsError(try catalog.reviewToken(for:wf))
        catalog.items[0].approved[file] = try Script.read(file).digest
        XCTAssertNotEqual(before,try catalog.reviewToken(for:wf))
        catalog.items[0].mode = .terminal
        XCTAssertThrowsError(try catalog.plan(for:wf))
        XCTAssertThrowsError(try catalog.plan(for:.workflow("Bad",steps:[wf.id],category:"Test")))
    }
    func testLayoutPrivacyAndRebind() throws {
        var catalog = Catalog()
        let a = try make(), b = try make("end.command"),c = try make("extra.command")
        var t = Tool(path:a,title:"Private server",note:"private-note",stopPath:b,port:4000)
        t.monitorConfig = Monitor(label:"private.launchd.job",httpPath:"/private")
        t.keyColor = 2; t.favorite = true; t.position = 1
        t.link(Conversation(title:"private chat"),to:a)
        let extra = Tool(path:c)
        var flow = Tool.workflow("Checklist",steps:[extra.id],category:"Work")
        flow.favorite = true; flow.position = 0
        catalog.insert([t,extra,flow])
        catalog.items[0].approved[a] = "fakehash"
        catalog.history = [Record(tool:t,action:.start,result:"secret-log")]
        let layout = try Layout(catalog,onlyFavorites:true)
        let url = root.appendingPathComponent("layout.json")
        try layout.write(to:url)
        let text = try String(contentsOf:url,encoding:.utf8)
        for key in [root.path,"private-note","private.launchd.job","private chat","secret-log","fakehash",t.id.uuidString,"/private","4000","approved","origins"] {
            XCTAssertFalse(text.contains(key),key)
        }
        let loaded = try Layout.read(url)
        XCTAssertEqual(loaded.keys.count,3)
        let all = Set(loaded.keys.map(\.id))
        XCTAssertThrowsError(try loaded.restored(bindings:[:],selected:all,into:Catalog()))
        let map = ["key-2.target":a,"key-2.stop":b,"key-3.target":c]
        let copy = try loaded.restored(bindings:map,selected:all,into:Catalog())
        XCTAssertEqual(copy.pinned.first?.title,"Checklist")
        XCTAssertEqual(copy.pinned.last?.keyColor,2)
        XCTAssertEqual(copy.pinned.last?.stopPath,b)
        XCTAssertTrue(copy.items.allSatisfy { $0.approved.isEmpty && $0.origins == nil && $0.port == nil })
        XCTAssertEqual(try copy.plan(for:copy.pinned[0]).first?.path,c)
        XCTAssertThrowsError(try loaded.restored(bindings:map,selected:all,into:catalog))
    }
    func testBatchManifest() throws {
        let l = Library(folder:root)
        let a = Registration(path:try make())
        var b = Registration(path:try make("b.command"))
        b.monitor = Monitor(label:"app.example")
        let m = Manifest(entries:[a,b])
        try l.enqueue(m)
        let items = try l.pending()
        XCTAssertEqual(items.count,2)
        XCTAssertTrue(items.allSatisfy { $0.1.approved.isEmpty && $0.1.allowPortCheck == nil })
        XCTAssertThrowsError(try l.enqueue(Manifest(entries:[a,a])))
        let url = root.appendingPathComponent("bad.json")
        let payload = ["version":1,"format":"taprow.manifest","entries":[["version":1,"path":a.path,"run":true]]] as [String:Any]
        try JSONSerialization.data(withJSONObject:payload).write(to:url)
        XCTAssertThrowsError(try Manifest.read(url))
    }
    func testCatalogRollback() throws {
        let l = Library(folder:root)
        var v1 = Catalog()
        v1.insert([Tool(path:try make())])
        let bytes = try JSONEncoder().encode(v1)
        try bytes.write(to:l.catalog)
        let state = try l.load()
        try l.save(state)
        XCTAssertEqual(try l.load().version,2)
        XCTAssertEqual(try Data(contentsOf:root.appendingPathComponent("catalog.before-v2.json")),bytes)
        XCTAssertEqual(try l.load().items,v1.items)
    }
}
