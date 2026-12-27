import Foundation

/// A fixed destination chosen on this Mac. Never search the parent or walk a folder.
public struct ResultLocation: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case file, folder }
    public let path: String
    public let kind: Kind

    public init(path: String, kind: Kind) {
        self.path = path
        self.kind = kind
    }

    public static func validName(_ name:String) -> Bool {
        !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && ![".",".."].contains(name) &&
        !name.contains("/") && !name.contains("\\") && name.utf8.count <= 255 &&
        name.rangeOfCharacter(from:.controlCharacters) == nil
    }
    /// A report that does not exist yet can be named inside a chosen folder.
    public func file(named name:String) -> ResultLocation? {
        guard kind == .folder, available, Self.validName(name) else { return nil }
        let target = URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent(name,isDirectory:false)
        let file = ResultLocation(path:target.path,kind:.file)
        return file.snapshot() == .unavailable ? nil : file
    }

    public enum Snapshot: Equatable, Sendable {
        case missing, unavailable
        case present(device:Int32, inode:UInt64, bytes:Int64, seconds:Int, nanos:Int)
    }

    public func snapshot() -> Snapshot { snapshot(metadataOnly:false) }
    func snapshot(metadataOnly:Bool) -> Snapshot {
        guard path.hasPrefix("/"), !path.utf8.contains(0),
              path == URL(fileURLWithPath:path).standardizedFileURL.path else { return .unavailable }
        var info = stat()
        guard lstat(path,&info) == 0 else { return errno == ENOENT ? .missing : .unavailable }
        let type = info.st_mode & S_IFMT
        guard type == (kind == .file ? S_IFREG : S_IFDIR) else { return .unavailable }
        if !metadataOnly {
            let url = URL(fileURLWithPath:path,isDirectory:kind == .folder)
            guard let values = try? url.resourceValues(forKeys:[.isPackageKey,.isAliasFileKey]),
                  values.isPackage != true, values.isAliasFile != true else { return .unavailable }
        }
        return .present(device:info.st_dev,inode:info.st_ino,bytes:info.st_size,
                        seconds:info.st_mtimespec.tv_sec,nanos:info.st_mtimespec.tv_nsec)
    }

    public var available: Bool {
        if case .present = snapshot() { return true }
        return false
    }

    public enum Change: Equatable, Sendable { case created, updated, unchanged, folder, missing, unavailable }
    public func change(since before:Snapshot, now:Snapshot) -> Change {
        switch now {
        case .missing: return .missing
        case .unavailable: return .unavailable
        case .present:
            if kind == .folder { return .folder }
            switch before {
            case .missing: return .created
            case .unavailable: return .unchanged
            case .present: return before == now ? .unchanged : .updated
            }
        }
    }
}
