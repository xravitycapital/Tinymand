import Foundation

/// Evidence for one history row. Keep metadata only, never the report or its sibling files.
public struct RunFile: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case created, updated, unchanged, replaced, missing, unverified, folder
        public var verified: Bool { self == .created || self == .updated }
        public var key: String {
            switch self {
            case .created: "本次生成"
            case .updated: "本次更新"
            case .unchanged: "文件未更新"
            case .replaced: "文件已变"
            case .missing: "文件缺失"
            case .unverified: "未核实"
            case .folder: "仅文件夹"
            }
        }
    }
    public let configuration: ResultLocation
    public let dynamic: Bool
    public private(set) var state: State = .unverified
    public private(set) var name: String?
    public private(set) var modified: Date?
    private var stamp: FileStamp?

    public init(configuration: ResultLocation, dynamic: Bool, target: ResultLocation,
                before: ResultLocation.Snapshot, after: ResultLocation.Snapshot, began: Date) {
        self.configuration = configuration
        self.dynamic = dynamic
        if dynamic {
            let child = URL(fileURLWithPath:target.path).lastPathComponent
            guard configuration.file(named:child) == target else { return }
        } else if configuration != target { return }
        switch target.change(since:before,now:after) {
        case .missing: state = .missing
        case .unavailable: break
        case .folder: state = .folder
        case .unchanged:
            state = before == .unavailable ? .unverified : .unchanged
            if state == .unchanged { name = URL(fileURLWithPath:target.path).lastPathComponent }
        case .created, .updated:
            guard case .present(_,_,_,let seconds,let nanos) = after else { return }
            let time = Date(timeIntervalSince1970:Double(seconds)+Double(nanos)/1e9)
            var info = stat()
            guard time >= began.addingTimeInterval(-1), lstat(target.path,&info) == 0, info.st_nlink == 1,
                  let observed = FileStamp(target.path), target.snapshot() == after else { return }
            stamp = observed
            name = URL(fileURLWithPath:target.path).lastPathComponent
            modified = time
            state = before == .missing ? .created : .updated
        }
    }
    /// Rebuild only from the current configuration. Never follow a stale absolute
    /// path in a log, even after importing or repairing a tool with the same name.
    public func current(for item:Tool?) -> (state:State,file:ResultLocation?) {
        guard let item, item.isScript, !item.isService, item.resultLocation == configuration,
              (item.reportsResult == true) == dynamic else { return (.unverified,nil) }
        guard state.verified else { return (state,nil) }
        guard let name, let stamp, let file = dynamic ? configuration.file(named:name) : configuration,
              file.kind == .file, URL(fileURLWithPath:file.path).lastPathComponent == name else { return (.unverified,nil) }
        switch file.snapshot() {
        case .missing: return (.missing,nil)
        case .unavailable: return (.unverified,nil)
        case .present:
            return FileStamp(file.path) == stamp ? (state,file) : (.replaced,nil)
        }
    }
}

public extension Record {
    enum Outcome: String, Sendable {
        case success = "成功", failure = "失败", cancelled = "已取消", unknown = "未知", opened = "已打开"
    }
    var outcome: Outcome {
        if result == "已取消" { return .cancelled }
        if failed { return .failure }
        switch result {
        case "执行成功": return .success
        case "已打开": return .opened
        default: return .unknown
        }
    }
    var began: Date { startedAt ?? date }
    var number:String { "#" + id.uuidString.prefix(8) }
    func outputState(for item:Tool?) -> (state:RunFile.State,file:ResultLocation?) {
        guard action == .start, outcome == .success, item?.id == tool, let runFile else { return (.unverified,nil) }
        return runFile.current(for:item)
    }
}
