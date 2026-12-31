import Foundation
import Darwin

/// One private receipt per run. Only an explicitly named, new or modified direct child qualifies.
public struct ResultChannel: Sendable {
    public let folder: ResultLocation
    public let receipt: URL
    private let device:Int32
    private let node:UInt64
    private let began:Date
    private let before:[String:ResultLocation.Snapshot]

    public init?(folder: ResultLocation) {
        var info = stat()
        guard folder.kind == .folder, folder.available, lstat(folder.path,&info) == 0 else { return nil }
        let began = Date()
        var incomplete = false
        let root = URL(fileURLWithPath:folder.path,isDirectory:true)
        guard let list = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[],
            options:[.skipsSubdirectoryDescendants,.skipsPackageDescendants],errorHandler:{ _,_ in incomplete = true; return false }) else { return nil }
        var prior = [String:ResultLocation.Snapshot]()
        for case let file as URL in list {
            guard prior.count < 2048 else { return nil }
            let target = root.appendingPathComponent(file.lastPathComponent,isDirectory:false)
            prior[file.lastPathComponent] = ResultLocation(path:target.path,kind:.file).snapshot(metadataOnly:true)
        }
        guard !incomplete else { return nil }
        self.began = began
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TinymandResult-"+UUID().uuidString,isDirectory:true)
        do { try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]) }
        catch { return nil }
        self.folder = folder
        receipt = dir.appendingPathComponent("result")
        device = info.st_dev
        node = info.st_ino
        before = prior
    }
    public var variables:[String:String] { ["TINYMAND_RESULT_FILE":receipt.path,"TINYMAND_RESULT_DIR":folder.path] }
    public func cleanup() {
        _ = unlink(receipt.path)
        _ = rmdir(receipt.deletingLastPathComponent().path)
    }

    public func verifiedFile() -> (ResultLocation,ResultLocation.Snapshot)? {
        guard let (target,old,now) = reportedFile(), [.created,.updated].contains(target.change(since:old,now:now)) else { return nil }
        return (target,old)
    }

    /// Keep a valid but unchanged or missing target distinct from a malformed receipt.
    public func reportedFile() -> (ResultLocation,ResultLocation.Snapshot,ResultLocation.Snapshot)? {
        let fd = open(receipt.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_nlink == 1, (1...256).contains(info.st_size) else { return nil }
        var bytes = [UInt8](repeating:0,count:257)
        let n = Darwin.read(fd,&bytes,bytes.count)
        guard n == info.st_size, var name = String(bytes:bytes.prefix(n),encoding:.utf8) else { return nil }
        if name.last == "\n" { name.removeLast() }
        guard lstat(folder.path,&info) == 0, info.st_dev == device, info.st_ino == node,
              let file = folder.file(named:name) else { return nil }
        let old = before[name] ?? .missing
        let after = file.snapshot()
        if after == .missing { return (file,old,after) }
        if old == .missing {
            // A renamed old file, a case variant or a hard link is not a newly created report.
            guard !before.values.contains(after), lstat(file.path,&info) == 0, info.st_nlink == 1,
                  max(Double(info.st_birthtimespec.tv_sec)+Double(info.st_birthtimespec.tv_nsec)/1e9,
                      Double(info.st_mtimespec.tv_sec)+Double(info.st_mtimespec.tv_nsec)/1e9) >= began.timeIntervalSince1970 else { return nil }
        }
        return (file,old,after)
    }
}
