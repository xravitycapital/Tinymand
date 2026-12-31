import Foundation

/// A text pattern compiled once. `String.range(of:options:.regularExpression)` compiles it on every call and is far slower.
struct Pattern: Sendable {
    private let regex: NSRegularExpression
    init(_ pattern: String, _ options: NSRegularExpression.Options = []) { regex = try! NSRegularExpression(pattern:pattern,options:options) }
    func match(_ text: String) -> NSTextCheckingResult? { regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) }
    func found(in text: String) -> Bool { match(text) != nil }
}

/// What the file system says about a file without opening it. Editing, replacing, moving,
/// changing permissions or changing attributes all alter it. The change time cannot be set back by ordinary tools.
public struct FileStamp: Codable, Equatable, Sendable {
    private let device: Int32, node: UInt64, size: Int64, mode: UInt16
    private let modified: [Int], changed: [Int]
    public init?(_ path: String) {
        var s = stat()
        guard lstat(path,&s) == 0 else { return nil }
        device = s.st_dev; node = s.st_ino; size = s.st_size; mode = s.st_mode
        modified = [s.st_mtimespec.tv_sec,s.st_mtimespec.tv_nsec]
        changed = [s.st_ctimespec.tv_sec,s.st_ctimespec.tv_nsec]
    }
    static func all(_ paths: [String]) -> [FileStamp]? {
        let stamps = paths.compactMap(FileStamp.init)
        return stamps.count == paths.count ? stamps : nil
    }
}

/// Remembers what was learned about files that have not changed since, so the background refresh does not read them again.
/// Only for showing state. Running a tool always reads and verifies its files from scratch with `Script.verified`.
public final class FileMemory: @unchecked Sendable {
    private struct Trust { let files: [String], approved: [String:String], mode: RunMode, service: Bool, stamps: [FileStamp], valid: Bool }
    struct Study { let files: [String], mode: RunMode, service: Bool, stamps: [FileStamp], facts: ToolFacts, digest: String }
    private let lock = NSLock()
    private var trust = [UUID:Trust]()
    private var studies = [UUID:Study]()
    /// How many times files had to be opened. Used by tests.
    public private(set) var reads = 0
    public init() {}

    /// Whether the user's confirmation still fits the script files.
    public func isTrusted(_ tool: Tool) -> Bool {
        guard let stamps = FileStamp.all(tool.files) else { return false }
        lock.lock()
        if let old = trust[tool.id], old.stamps == stamps, old.files == tool.files, old.approved == tool.approved,
           old.mode == tool.mode, old.service == tool.isService { lock.unlock(); return old.valid }
        reads += 1
        lock.unlock()
        let valid = (try? Script.verified(tool)) != nil
        // A file that changed while it was being read is looked at again next time.
        guard FileStamp.all(tool.files) == stamps else { return valid }
        lock.withLock { trust[tool.id] = Trust(files:tool.files,approved:tool.approved,mode:tool.mode,service:tool.isService,stamps:stamps,valid:valid) }
        return valid
    }
    func study(_ tool: Tool) -> Study? {
        guard let stamps = FileStamp.all(tool.files) else { return nil }
        return lock.withLock {
            guard let old = studies[tool.id], old.stamps == stamps, old.files == tool.files, old.mode == tool.mode, old.service == tool.isService else { reads += 1; return nil }
            return old
        }
    }
    func keep(_ tool: Tool, _ stamps: [FileStamp], _ facts: ToolFacts, _ digest: String) {
        lock.withLock { studies[tool.id] = Study(files:tool.files,mode:tool.mode,service:tool.isService,stamps:stamps,facts:facts,digest:digest) }
    }
    /// A refresh the user asked for starts over.
    public func forget() { lock.withLock { trust = [:]; studies = [:] } }
}
