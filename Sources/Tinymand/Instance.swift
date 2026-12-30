import AppKit
import HubCore
import Darwin

/// Acquire before constructing Store. A second Finder launch must not write
/// the same library, even if launched from a separate copy of the bundle.
final class LibraryLease {
    private let fd:Int32
    init?(folder:URL) {
        do { try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]) }
        catch { return nil }
        let file = folder.appendingPathComponent(".instance")
        let descriptor = open(file.path,O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK,0o600)
        guard descriptor >= 0 else { return nil }
        var st = stat()
        guard fstat(descriptor,&st) == 0, st.st_uid == getuid(), st.st_mode & S_IFMT == S_IFREG,
              flock(descriptor,LOCK_EX | LOCK_NB) == 0 else { close(descriptor); return nil }
        fd = descriptor
    }
    deinit { close(fd) }
}

@MainActor enum AppInstance {
    static let reopen = Notification.Name("xyz.xravity.taprow.showWindow")
    private static var lease:LibraryLease?
    static func openStore() -> Store {
        let library = Library()
        let other = Bundle.main.bundleIdentifier.flatMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier:id).first {
                $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching
            }
        }
        guard other == nil, let handle = LibraryLease(folder:library.folder) else {
            if let other {
                other.activate(options:[])
                DistributedNotificationCenter.default().postNotificationName(reopen,object:nil,userInfo:nil,deliverImmediately:true)
            } else {
                let alert = NSAlert()
                alert.messageText = L("资料库读取失败")
                alert.informativeText = L("无法读取资料库，已暂停保存")
                alert.runModal()
            }
            exit(0)
        }
        lease = handle
        return Store(library:library)
    }
}
