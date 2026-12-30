import CoreServices
import Foundation

/// Follows folders through the system's own change log, so nothing has to be polled.
/// It only sees names. What a file holds is read later, by the ordinary checks.
public final class FolderWatch: @unchecked Sendable {
    private final class Box { let suffix: [CChar], found: @Sendable ([String]) -> Void
        init(_ suffix: String, _ found: @escaping @Sendable ([String]) -> Void) { self.suffix = suffix.utf8CString.dropLast(); self.found = found } }
    private var stream: FSEventStreamRef?
    /// The newest change already seen. Passing it back later also brings what happened in between.
    public var position: UInt64 { stream.map(FSEventStreamGetLatestEventId) ?? 0 }
    /// `delay` gathers a burst of changes, so a pair of files written together arrives together.
    public init?(_ folders: [String], suffix: String, skipping: [String] = [], since: UInt64? = nil, delay: TimeInterval = 3,
                 found: @escaping @Sendable ([String]) -> Void) {
        let now = FSEventsGetCurrentEventId()
        var context = FSEventStreamContext(version:0,info:Unmanaged.passRetained(Box(suffix,found)).toOpaque(),retain:nil,
            release:{ if let p = $0 { Unmanaged<Box>.fromOpaque(p).release() } },copyDescription:nil)
        let changed: FSEventStreamCallback = { _,info,count,paths,flags,_ in
            guard let info else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue(), size = box.suffix.count
            let names = paths.assumingMemoryBound(to:UnsafePointer<CChar>.self)
            var hits = Set<String>()
            // Compared as plain bytes, because a busy folder reports thousands of unrelated changes.
            for i in 0..<count where flags[i] & UInt32(kFSEventStreamEventFlagItemRemoved) == 0 || flags[i] & UInt32(kFSEventStreamEventFlagItemCreated) != 0 {
                let length = strlen(names[i])
                if length > size, strncasecmp(names[i]+length-size,box.suffix,size) == 0 { hits.insert(String(cString:names[i])) }
            }
            if !hits.isEmpty { box.found(hits.sorted()) }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents)
        let start = since.flatMap { $0 > 0 && $0 <= now ? $0 : nil } ?? UInt64(kFSEventStreamEventIdSinceNow)
        guard let stream = FSEventStreamCreate(nil,changed,&context,folders as CFArray,start,delay,flags) else { return nil }
        // The system accepts eight at most.
        if !skipping.isEmpty { FSEventStreamSetExclusionPaths(stream,Array(skipping.prefix(8)) as CFArray) }
        FSEventStreamSetDispatchQueue(stream,DispatchQueue(label:"Tinymand.watch",qos:.utility))
        guard FSEventStreamStart(stream) else { FSEventStreamInvalidate(stream); FSEventStreamRelease(stream); return nil }
        self.stream = stream
    }
    deinit { if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) } }
}

/// Tools that appeared by themselves and that the user has not looked at yet.
public enum Arrivals {
    /// Places where assistants keep test data and build leftovers. A tool made for the user is never there.
    static let scraps: Set<String> = ["dist","tests","fixtures","__tests__","testdata","build",".build"]
    public static func skipped(_ home: String) -> [String] {
        ["Library",".Trash",".codex",".claude",".cache",".npm",".cargo",".local"].map { home + "/" + $0 }
    }
    /// The same rules as the first search: an ordinary file of this user, outside packages and hidden folders.
    public static func accepts(_ path: String, under roots: [String], shells:[String] = []) -> Bool {
        guard let root = roots.filter({ path.hasPrefix($0 + "/") }).max(by:{ $0.count < $1.count }) else { return false }
        let parts = path.dropFirst(root.count + 1).split(separator:"/").map(String.init)
        guard let name = parts.last, name.lowercased().hasSuffix(".command") ||
              (shells.contains(root) && Script.extensions.contains((name as NSString).pathExtension.lowercased())), !parts.contains(where:{ $0.hasPrefix(".") }),
              !parts.dropLast().contains(where:{ DiskSweep.passes($0) == false || scraps.contains($0.lowercased()) }) else { return false }
        let real = URL(fileURLWithPath:path).resolvingSymlinksInPath().path
        let base = URL(fileURLWithPath:root).resolvingSymlinksInPath().path
        return real == base + "/" + parts.joined(separator:"/") && DiskSweep.ordinary(path)
    }
}
public extension Catalog {
    /// Newest first. Looking at a tool, pinning it, or putting it away settles it.
    var arrived: [Tool] {
        (arrivals ?? []).reversed().compactMap { id in items.first { $0.id == id } }.filter { $0.approved.isEmpty && !$0.favorite && !$0.isArchived }
    }
    /// Adds tools that turned up by themselves. Never confirms, pins or runs anything.
    @discardableResult mutating func welcome(_ found: [Tool]) -> [UUID] {
        var added = [UUID]()
        for tool in found {
            if let i = items.firstIndex(where:{ !Set($0.files).isDisjoint(with:tool.files) }) {
                let collisions = items.filter { $0.id != items[i].id && !Set($0.files).isDisjoint(with:tool.files) }
                guard !collisions.contains(where:{ !$0.approved.isEmpty || pinnedAnywhere($0) || referenced($0) || $0.isArchived }) else { continue }
                // The assistant may name a file a moment after writing it. A tool already in use keeps what it has.
                guard items[i].approved.isEmpty, !items[i].hasRegistrationOptions,arrivals?.contains(items[i].id) == true, Set(items[i].files).isSubset(of:tool.files) else { continue }
                var better = tool
                better.id = items[i].id; better.added = items[i].added; better.background = items[i].background; better.origins = tool.origins ?? items[i].origins
                better.favorite = items[i].favorite; better.position = items[i].position; better.keyTitle = items[i].keyTitle
                better.keySymbol = items[i].keySymbol; better.keyColor = items[i].keyColor; better.archivedAt = items[i].archivedAt
                items[i] = better
                // A stop script that came first is now part of this tool.
                items.removeAll { $0.id != better.id && $0.approved.isEmpty && !$0.favorite && !Set($0.files).isDisjoint(with:better.files) }
            } else if insert([tool]) == 1 { added.append(tool.id) }
        }
        let alive = Set(items.map(\.id))
        arrivals = Array(((arrivals ?? []) + added).filter(alive.contains).suffix(60))
        return added
    }
    mutating func settle(_ id: UUID? = nil) { if let id { arrivals?.removeAll { $0 == id } } else { arrivals = nil } }
}
