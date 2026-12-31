import Foundation

public enum Live: Equatable {
    case paused, closing, ready, degraded, process, unloaded, waiting
    case working, listening, offline, unprobed, unknown, idle, success, failure, terminal
    public var active: Bool { [.working, .listening, .terminal, .ready, .process].contains(self) }
    public var title: String {
        switch self {
        case .paused: "已暂停"
        case .closing: "正在关闭"
        case .ready: "已就绪"
        case .degraded: "检查异常"
        case .process: "进程运行中"
        case .unloaded: "已关闭"
        case .waiting: "未运行"
        case .working: "执行中"
        case .listening: "运行中"
        case .terminal: "终端运行中"
        case .offline: "未运行"
        case .unprobed: "待检查"
        case .unknown: "状态未知"
        case .idle: "待使用"
        case .success: "上次成功"
        case .failure: "上次失败"
        }
    }
    public static func resolve(item: Tool, executing: Bool, terminal: Bool,
                               listening: Bool?, last: Record?) -> Live {
        if listening == true { return .listening }
        if executing { return .working }
        if terminal { return .terminal }
        if item.port != nil { return listening == false ? .offline : .unprobed }
        if item.stopPath != nil { return .unknown }
        guard let last else { return .idle }
        if last.result == "已取消" { return .idle }
        if last.result == "已交给终端" || last.result == "终端状态未知" || last.result == "执行中" { return .unknown }
        return last.failed ? .failure : .success
    }
}
public extension Catalog {
    var pinned: [Tool] { workspaceKeys }
    var defaultKeys: [Tool] {
        items.filter { $0.favorite && !$0.isArchived }.sorted {
            let a = $0.position ?? .max, b = $1.position ?? .max
            return a != b ? a < b : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
    mutating func move(_ item: Tool, by delta: Int) {
        var order = pinned.map(\.id)
        guard let i = order.firstIndex(of:item.id), order.indices.contains(i+delta) else { return }
        order.swapAt(i,i+delta)
        if let index = spaces.firstIndex(where:{ $0.id == activeSpace }) {
            var ids = spaces[index].toolIDs
            guard let x = ids.firstIndex(of:item.id), let y = ids.firstIndex(of:order[i]) else { return }
            ids.swapAt(x,y)
            workspaces?[index].toolIDs = ids
            return
        }
        for i in items.indices where items[i].favorite && !items[i].isArchived { items[i].position = order.firstIndex(of:items[i].id) }
    }
}
