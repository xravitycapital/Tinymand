import Foundation
import Darwin
#if canImport(FrameReader)
import FrameReader
#endif

/// No history files are opened to populate the initial list.
public struct AssistantProjects: Sendable {
    public struct Folder: Hashable, Identifiable, Sendable {
        public var id: String { path }
        public let client: String
        public let path: String
        public init(_ client: String, _ path: String) { self.client = client; self.path = path }
    }
    let home, codex, claude, deepSeek, cursor, openCode, support: URL
    public init(home: URL, environment: [String:String] = [:]) {
        self.home = home
        func location(_ key: String, _ fallback: String) -> URL {
            guard let path = environment[key], Self.local(path) else { return home.appendingPathComponent(fallback) }
            return URL(fileURLWithPath:path).standardizedFileURL
        }
        codex = location("CODEX_HOME",".codex")
        claude = location("CLAUDE_CONFIG_DIR",".claude")
        deepSeek = location("DSH_HOME",".dsh")
        cursor = home.appendingPathComponent(".cursor")
        openCode = location("XDG_DATA_HOME",".local/share").appendingPathComponent("opencode")
        support = home.appendingPathComponent("Library/Application Support")
    }
    static func local(_ path:String) -> Bool {
        path.hasPrefix("/") && !path.hasPrefix("//") && !path.hasPrefix("/net/") && !path.hasPrefix("/Network/") &&
        !path.hasPrefix("/automount/") && path.utf8.count < 4096 && path.count > 1 &&
        path.rangeOfCharacter(from:.controlCharacters) == nil
    }
    static func directory(_ path: String) -> Bool {
        var st = stat()
        guard local(path), lstat(path,&st) == 0, st.st_mode & S_IFMT == S_IFDIR,
              st.st_flags & UInt32(SF_DATALESS) == 0 else { return false }
        var volume = statfs()
        return statfs(path,&volume) == 0 && volume.f_flags & UInt32(MNT_LOCAL) != 0
    }
    public var common:[Folder] {
        var choices = [Folder](), seen = Set<String>()
        func offer(_ name: String, _ url:URL) {
            let path = url.standardizedFileURL.path
            if seen.insert(path).inserted, Self.directory(path) { choices.append(Folder(name,path)) }
        }
        for (name,base,child) in [("Codex",codex,"worktrees"),("Codex",codex,"workspaces"),
                                  ("Claude",claude,"worktrees"),("DeepSeek Harness",deepSeek,"workspaces"),
                                  ("Cursor",cursor,"worktrees"),("OpenCode",openCode,"worktree")] {
            offer(name,base.appendingPathComponent(child))
        }
        for leaf in ["Codex","Claude","Claude Code","DeepSeek Harness","deepseek-harness","Cursor","OpenCode"] {
            for root in [home.appendingPathComponent("Documents"),home] {
                offer(leaf,root.appendingPathComponent(leaf))
            }
        }
        return choices
    }

    public struct Leads: Sendable {
        public var projects = [Folder]()
        /// Exact targets of write/edit operations, never free-text mentions.
        public var targets = [String]()
        public var incomplete = false
        public init() {}
    }
    public func leads(stop:@escaping @Sendable () -> Bool = { Task.isCancelled }) -> Leads {
        let index = AssistantIndex(self,stop:stop)
        index.collect()
        var leads = Leads()
        for path in index.projects.keys.sorted() {
            if stop() { return Leads() }
            guard path != home.path, !["/Users","/System","/Applications","/Library","/Volumes","/private","/usr"].contains(path),
                  Self.directory(path) else { continue }
            leads.projects.append(Folder(index.projects[path]!,path))
        }
        leads.targets = index.matches.compactMap { path,trace in
            guard trace.score >= 60, Script.extensions.contains((path as NSString).pathExtension.lowercased()), !stop() else { return nil }
            // Do not open paths mentioned by assistants. Check only if selected during the scan.
            return path
        }.sorted()
        leads.incomplete = index.partial
        return leads
    }
}

enum LocalHistory {
    static let mib = 1024*1024
    static func read(_ url: URL, limit: Int = 24*mib) -> Data? {
        guard limit > 0 else { return nil }
        var st = stat()
        guard lstat(url.path,&st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_uid == getuid(),
              st.st_flags & UInt32(SF_DATALESS) == 0, st.st_size > 0 else { return nil }
        let fd = open(url.path,O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? file.close() }
        var actual = stat()
        guard fstat(fd,&actual) == 0, actual.st_dev == st.st_dev, actual.st_ino == st.st_ino,
              let data = try? file.read(upToCount:min(limit,24*mib)) else { return nil }
        guard url.pathExtension == "zstd" else { return data }
        #if canImport(FrameReader)
        var result = Data(count:min(limit,24*mib))
        let count = result.withUnsafeMutableBytes { output in
            data.withUnsafeBytes { input in
                tm_decode_frames(input.bindMemory(to:UInt8.self).baseAddress,input.count,
                                 output.bindMemory(to:UInt8.self).baseAddress,output.count)
            }
        }
        guard count > 0 else { return nil }
        result.count = count
        return result
        #else
        return nil
        #endif
    }

    static func recent(_ folder:URL, since:Date = .distantPast, stop:() -> Bool, accept:(URL)->Bool) -> [URL] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]
        guard AssistantProjects.directory(folder.path),
              let walk = FileManager.default.enumerator(at:folder,includingPropertiesForKeys:Array(keys),
                  options:[.skipsPackageDescendants,.skipsHiddenFiles]) else { return [] }
        var files = [(Date,URL)](), visited = 0
        for case let file as URL in walk {
            visited += 1
            if stop() || visited > 50000 { break }
            if walk.level > 12 { walk.skipDescendants(); continue }
            guard accept(file), let values = try? file.resourceValues(forKeys:keys),
                  values.isRegularFile == true, values.isSymbolicLink == false,
                  let date = values.contentModificationDate, date >= since else { continue }
            files.append((date,file))
        }
        return files.sorted { $0.0 > $1.0 }.prefix(800).map(\.1)
    }
}
