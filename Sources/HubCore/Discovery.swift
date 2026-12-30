import Foundation
import Darwin

/// Sweep user-accessible local project locations. No Spotlight dependency, no elevation.
/// Only open ordinary files owned by the current user. Shell scripts require opt-in per project.
public struct DiskSweep: Sendable {
    public struct Report: Sendable {
        public var paths = [String]()
        public var folders = 0
        public var unreadable = 0
        public var skippedPaths = [String]()
        public var limited = false
        mutating func skip(_ path:String) { unreadable += 1; if skippedPaths.count < 20 { skippedPaths.append(path) } }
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
    public static func exactTarget(_ path:String) -> Bool {
        guard AssistantProjects.local(path),Script.extensions.contains((path as NSString).pathExtension.lowercased()),
              URL(fileURLWithPath:path).resolvingSymlinksInPath().path == path,
              AssistantProjects.directory((path as NSString).deletingLastPathComponent) else { return false }
        return ordinary(path)
    }
    public func discover(roots:[URL],excluding:Set<String>,scoped:Bool = false,shells:Set<String> = [],cancelled:()->Bool = { Task.isCancelled },
                         progress:(Int,Int)->Void = {_,_ in}) -> Report {
        var report = Report(), found = Set<String>()
        var lastUpdate = Date.distantPast
        let uid = getuid()
        var visited = Set<String>()
        for root in roots {
            if scoped && !AssistantProjects.directory(root.path) { report.skip(root.path); continue }
            var rootInfo = stat()
            guard lstat(root.path,&rootInfo) == 0, (rootInfo.st_mode & S_IFMT) == S_IFDIR else { report.skip(root.path); continue }
            let tag = "\(rootInfo.st_dev)-\(rootInfo.st_ino)"
            guard visited.insert(tag).inserted else { continue }
            let allowShell = scoped && shells.contains(root.path)
            var pending = [root.path]
            while let dir = pending.popLast() {
                if cancelled() { report.stopped = true; return report }
                let fd = open(dir,O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard fd >= 0 else { report.skip(dir); continue }
                var info = stat()
                guard fstat(fd,&info) == 0, info.st_dev == rootInfo.st_dev else { close(fd); continue }
                guard let stream = fdopendir(fd) else { close(fd); report.skip(dir); continue }
                defer { closedir(stream) }
                report.folders += 1
                if scoped && report.folders > 100000 { report.limited = true; return report }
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
                        if scoped && Arrivals.scraps.contains(name.lowercased()) { continue }
                        pending.append(dir + "/" + name)
                    } else if name.lowercased().hasSuffix(".command") || (allowShell && Script.extensions.contains((name as NSString).pathExtension.lowercased())) {
                        var attr = stat()
                        guard fstatat(fd,name,&attr,AT_SYMLINK_NOFOLLOW) == 0,attr.st_mode & S_IFMT == S_IFREG,
                              attr.st_uid == uid, attr.st_size > 0,attr.st_size <= 1_048_576,
                              (attr.st_flags & UInt32(SF_DATALESS)) == 0 else { continue }
                        let path = URL(fileURLWithPath:dir + "/" + name).standardizedFileURL.path
                        if !excluding.contains(path), found.insert(path).inserted {
                            report.paths.append(path)
                            if scoped && found.count >= 500 { report.limited = true; return report }
                        }
                    }
                }
            }
        }
        return report
    }
}
