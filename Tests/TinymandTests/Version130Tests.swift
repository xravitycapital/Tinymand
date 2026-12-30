import XCTest
import SwiftUI
@testable import HubCore
@testable import TapRow

@MainActor final class Version130Tests:XCTestCase {
    private var home:URL!
    private let fm = FileManager.default
    override func setUp() async throws {
        _ = NSApplication.shared
        home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:home,withIntermediateDirectories:true)
    }
    override func tearDown() async throws { try fm.removeItem(at:home) }
    private func file(_ name:String) throws -> String {
        let url = home.appendingPathComponent(name)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(("#!/bin/sh\ntouch '"+home.path+"/ran'").utf8).write(to:url)
        return url.path
    }
    private func store() -> Store {
        Store(library:Library(folder:home.appendingPathComponent("Library")),refreshEnabled:false,tracer:Tracer(records:[]),watchHome:home.path)
    }
    func testProjectScopeScanOnceNoImplicitWatchOrApproval() async throws {
        let tool = try file("Codex/run.command")
        _ = try file("Codex/ignored.sh"); _ = try file("Codex/tests/fixture.command")
        let unrelated = try file("Claude/work.command")
        let s = store()
        s.data.needsWelcome = true
        s.discoverProjects([home.path+"/Codex"],watch:false,targets:[unrelated])
        await s.sweepTask?.value
        XCTAssertFalse(s.data.monitor); XCTAssertTrue(s.watchedFolders.isEmpty)
        XCTAssertEqual(s.data.items.map(\.path),[tool]); XCTAssertEqual(s.data.arrived.count,1)
        XCTAssertTrue(s.data.pinned.isEmpty); XCTAssertTrue(s.data.history.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath:home.path+"/ran"))
        let arrival = try XCTUnwrap(s.data.arrived.first)
        s.dismissArrival(arrival)
        XCTAssertTrue(s.data.arrived.isEmpty); XCTAssertTrue(s.data.items[0].approved.isEmpty)
    }
    func testSelectedWatchIncludesOnlyOptedInShellRootsAndPreservesMetadata() async throws {
        let a = try file(".codex/worktrees/p/a.command"), b = try file(".codex/worktrees/p/b.zsh")
        let other = try file("else/c.bash")
        let dir = home.path+"/.codex/worktrees"
        let s = store(); s.data.monitor = false; s.data.watchHomeFolder = false
        s.data.roots = [home.path+"/else"]
        s.discoverProjects([dir],watch:true,includeShell:true)
        await s.sweepTask?.value
        XCTAssertEqual(Set(s.data.items.map(\.path)),[a,b]); XCTAssertEqual(s.watchedFolders,[dir])
        XCTAssertEqual(s.data.pausedRoots,[home.path+"/else"])
        XCTAssertTrue(Arrivals.accepts(b,under:[home.path,dir],shells:[dir]))
        XCTAssertFalse(Arrivals.accepts(other,under:[home.path,dir],shells:[dir]))
        let id = s.data.items[0].id
        s.data.items[0].title = "Custom"; s.data.items[0].note = "My note"
        let added = try file(".codex/worktrees/p/added.sh")
        s.scan(atLaunch:true); await s.sweepTask?.value
        XCTAssertTrue(s.data.items.contains { $0.path == added })
        XCTAssertEqual(s.data.items.count,3); XCTAssertEqual(s.data.items[0].id,id)
        XCTAssertEqual(s.data.items[0].title,"Custom"); XCTAssertEqual(s.data.items[0].note,"My note")
        XCTAssertTrue(s.data.items.allSatisfy { $0.approved.isEmpty }); XCTAssertTrue(s.data.history.isEmpty)
    }
    func testCancellationDoesNotSavePartialResultsOrIgnoredPaths() async throws {
        let file = try file("project/run.command")
        let s = store(); s.data.watchHomeFolder = false
        let root = home.path+"/project"
        s.discoverProjects([root],watch:false)
        s.sweepTask?.cancel(); await s.sweepTask?.value
        XCTAssertTrue(s.data.items.isEmpty); XCTAssertEqual(s.discovery?.stopped,true)
        s.data.ignored = [file]
        s.discoverProjects([root,root+"/absent"],watch:false)
        await s.sweepTask?.value
        XCTAssertTrue(s.data.items.isEmpty); XCTAssertEqual(s.discovery?.skippedPaths,[root+"/absent"])
    }
    func testExactTargetsDoNotBecomeWatchedFoldersOrFollowSymlinks() async throws {
        let one = try file("topic/one.command")
        _ = try file("topic/two.command")
        let link = home.appendingPathComponent("alias.command")
        try fm.createSymbolicLink(atPath:link.path,withDestinationPath:one)
        let s = store(); s.data.needsWelcome = true
        s.allowTracing()
        s.discoverProjects([],watch:true,targets:[one,link.path])
        await s.sweepTask?.value
        XCTAssertEqual(s.data.items.map(\.path),[one]); XCTAssertFalse(s.data.monitor)
        XCTAssertTrue(s.data.roots.isEmpty); XCTAssertTrue(s.data.history.isEmpty)
    }
    func testConsentMigrationDropsAutomaticExcerptsPreservesManualLinksAndKeys() async throws {
        let s = store(), path = try file("project/demo.command")
        var tool = Tool(path:path)
        tool.favorite = true; tool.approved[path] = "fixture"
        tool.link(Conversation(client:.claude,title:"Manual",thread:"example"),to:path)
        tool.learn(Background(source:"Codex",title:"Automatic excerpt",evidence:.created),about:path)
        var catalog = Catalog(); catalog.items = [tool]; catalog.readChats = true
        try fm.createDirectory(at:s.library.folder,withIntermediateDirectories:true)
        try JSONEncoder().encode(catalog).write(to:s.library.catalog)
        let next = store()
        XCTAssertNil(next.data.readChats); XCTAssertNil(next.data.items[0].background)
        XCTAssertEqual(next.data.pinned.map(\.id),[tool.id]); XCTAssertEqual(next.data.items[0].approved,tool.approved)
        next.data.items = [tool]; next.save()
        let saved = try next.library.load()
        XCTAssertNil(saved.items[0].background); XCTAssertEqual(saved.items[0].origins,tool.origins)
        next.forbidTracing(); XCTAssertEqual(next.data.items[0].origins,tool.origins)
        let backup = try ManualBackup(next.data).catalog
        XCTAssertNil(backup.items[0].origins); XCTAssertNil(backup.shellRoots); XCTAssertFalse(backup.monitor)
    }
    func testLibraryLeaseIsExclusiveAndReleasedAfterQuit() async throws {
        var first:LibraryLease? = LibraryLease(folder:home)
        XCTAssertNotNil(first)
        XCTAssertNil(LibraryLease(folder:home))
        first = nil
        XCTAssertNotNil(LibraryLease(folder:home))
    }
}
