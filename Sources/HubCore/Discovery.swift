import Foundation
import Darwin

/// Sweep user-accessible local project locations. No Spotlight dependency, no elevation.
/// Only open ordinary .command files owned by the current user, never links or packages.
public struct DiskSweep: Sendable {
    public struct Report: Sendable {
        public var paths = [String]()
        public var folders = 0
        public var unreadable = 0
        public var stopped = false
        public init() {}
    }
    public init() {}
    public static func localRoots() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var roots = [home,home.appendingPathComponent("Library/Scripts"),
                     home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"),
                     home.appendingPathComponent("Library/CloudStorage"),
                     URL(fileURLWithPath:"/Users/Shared"),URL(fileURLWithPath:"/Library/Scripts"),
                     URL(fileURLWithPath:"/usr/local")]
        let os: Set<String> = ["System","Volumes","dev","bin","sbin","usr","private","Network","Users","Library","cores","net","home"]
        let visible = (try? fm.contentsOfDirectory(at:URL(fileURLWithPath:"/"),includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
        roots += visible.filter { !os.contains($0.lastPathComponent) }
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys:[.volumeIsLocalKey],options:.skipHiddenVolumes) ?? []
        roots += volumes.filter {
            $0.path.hasPrefix("/Volumes/") && (try? $0.resourceValues(forKeys:[.volumeIsLocalKey]).volumeIsLocal) == true
        }
        return roots.filter { url in
            var st = stat()
            return lstat(url.path,&st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
        }
    }
    private static let skip:Set<String> = [
        "node_modules","Library","Caches","DerivedData","__pycache__","venv","Pods","vendor",
        "site-packages","Backups.backupdb","Trash","target","Carthage"
    ]
    private static let packages:Set<String> = [
        "app","framework","bundle","photoslibrary","photolibrary","xcarchive","xcresult","plugin",
        "kext","pkg","backupbundle","sparsebundle","xcodeproj","appex","timemachine","vmdk","lproj"
    ]
    /// Whether the search enters a folder of this name.
    static func passes(_ folder: String) -> Bool { !skip.contains(folder) && !packages.contains((folder as NSString).pathExtension.lowercased()) }
    /// A regular, local, non-empty file of the current user. Never a link.
    static func ordinary(_ path: String) -> Bool {
        var s = stat()
        return lstat(path,&s) == 0 && s.st_mode & S_IFMT == S_IFREG && s.st_uid == getuid() && s.st_size > 0 && s.st_size <= 1_048_576
            && s.st_flags & UInt32(SF_DATALESS) == 0
    }
    public func discover(roots:[URL],excluding:Set<String>,cancelled:()->Bool = { Task.isCancelled },
                         progress:(Int,Int)->Void = {_,_ in}) -> Report {
        var report = Report(), found = Set<String>()
        var lastUpdate = Date.distantPast
        let uid = getuid()
        var visited = Set<String>()
        for root in roots {
            var rootInfo = stat()
            guard lstat(root.path,&rootInfo) == 0, (rootInfo.st_mode & S_IFMT) == S_IFDIR else { report.unreadable += 1; continue }
            let tag = "\(rootInfo.st_dev)-\(rootInfo.st_ino)"
            guard visited.insert(tag).inserted else { continue }
            var pending = [root.path]
            while let dir = pending.popLast() {
                if cancelled() { report.stopped = true; return report }
                let fd = open(dir,O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard fd >= 0 else { report.unreadable += 1; continue }
                var info = stat()
                guard fstat(fd,&info) == 0, info.st_dev == rootInfo.st_dev else { close(fd); continue }
                guard let stream = fdopendir(fd) else { close(fd); report.unreadable += 1; continue }
                defer { closedir(stream) }
                report.folders += 1
                if Date().timeIntervalSince(lastUpdate) > 0.35 {
                    progress(report.folders,report.paths.count)
                    lastUpdate = Date()
                }
                while let e = readdir(stream) {
                    if cancelled() { report.stopped = true; return report }
                    let type = Int32(e.pointee.d_type)
                    guard type == DT_DIR || type == DT_REG || type == DT_UNKNOWN else { continue }
                    let name = withUnsafePointer(to:&e.pointee.d_name) { ptr in
                        ptr.withMemoryRebound(to:CChar.self,capacity:1024) { String(validatingUTF8:$0) }
                    }
                    guard let name,!name.hasPrefix(".") else { continue }
                    var directory = type == DT_DIR
                    if type == DT_UNKNOWN {
                        var meta = stat()
                        guard fstatat(fd,name,&meta,AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                        directory = (meta.st_mode & S_IFMT) == S_IFDIR
                        guard directory || meta.st_mode & S_IFMT == S_IFREG else { continue }
                    }
                    if directory {
                        guard !Self.skip.contains(name), !Self.packages.contains((name as NSString).pathExtension.lowercased()) else { continue }
                        pending.append(dir + "/" + name)
                    } else if name.lowercased().hasSuffix(".command") {
                        var attr = stat()
                        guard fstatat(fd,name,&attr,AT_SYMLINK_NOFOLLOW) == 0,attr.st_mode & S_IFMT == S_IFREG,
                              attr.st_uid == uid, attr.st_size > 0,attr.st_size <= 1_048_576,
                              (attr.st_flags & UInt32(SF_DATALESS)) == 0 else { continue }
                        let path = URL(fileURLWithPath:dir + "/" + name).standardizedFileURL.path
                        if !excluding.contains(path), found.insert(path).inserted { report.paths.append(path) }
                    }
                }
            }
        }
        return report
    }
}
