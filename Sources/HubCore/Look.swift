import Foundation

/// How a tool is told apart at a glance: by a sign for what it does. Color is kept for “this is running”.
public enum Look {
    public static func symbol(for category: String) -> String {
        switch category {
        case "AI 服务": "sparkles"
        case "科研工具": "books.vertical"
        case "教学工具": "graduationcap"
        case "内容生产": "text.book.closed"
        case "系统维护": "wrench.and.screwdriver"
        case "开发工具": "terminal"
        case "工作流": "arrow.triangle.branch"
        default: "square.grid.2x2"
        }
    }
    public static func symbol(_ tool: Tool) -> String {
        if let own = tool.keySymbol { return own }
        if tool.kind == .workflow { return symbol(for:"工作流") }
        if tool.kind == .application { return "app" }
        let name = (tool.title + " " + URL(fileURLWithPath:tool.path).deletingPathExtension().lastPathComponent).lowercased()
        if let hit = signs.first(where:{ $0.words.contains(where:name.contains) }) { return hit.symbol }
        return tool.kind == .document ? "folder" : symbol(for:tool.category)
    }
    private static let signs: [(symbol:String,words:[String])] = [
        ("wifi",["网络","网速","掉线","wifi","wi-fi","vpn","network"]), ("arrow.triangle.2.circlepath",["同步","备份","sync","backup"]),
        ("newspaper",["日报","新闻","资讯","news","digest"]), ("chart.line.uptrend.xyaxis",["周报","报告","投研","行情","股票","预警","report","stock"]),
        ("arrow.down.circle",["下载","安装","更新","download","install","update"]), ("trash",["清理","卸载","clean"]),
        ("waveform",["语音","录音","音频","voice","audio","speech"]), ("film",["视频","video"]), ("photo",["图片","照片","截图","image","photo"]),
        ("envelope",["邮件","邮箱","mail"]), ("calendar",["日历","日程","calendar"]), ("note.text",["笔记","备忘","note"]),
        ("quote.opening",["论文","文献","zotero","paper"]), ("graduationcap",["上课","课堂","课程","教学","course","class"]),
        ("gamecontroller",["游戏","game"]), ("cpu",["qwen","llama","ollama","模型","mlx","model"]), ("bubble.left",["claude","codex","对话","聊天","chat"]),
        ("globe",["网页","网站","导航","浏览器","工作台","中枢","web","site","browser","dashboard","workbench"]),
        ("stethoscope",["诊断","检查","检测","diagnos","check"]), ("shippingbox",["打包","发布","部署","build","deploy","release"])
    ]
}

/// The few things a desktop widget needs. It holds names and looks only, never a path, a note or a conversation.
public struct Shelf: Codable, Equatable, Sendable {
    public struct Key: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID, title: String, symbol: String
        public init(_ tool: Tool) { id = tool.id; title = tool.displayKey; symbol = Look.symbol(tool) }
        public init(id: UUID, title: String, symbol: String) { self.id = id; self.title = title; self.symbol = symbol }
    }
    public var keys: [Key]
    /// Shown while there are no keys, in the language Tinymand uses.
    public var hint: String
    public init(keys: [Key], hint: String) { self.keys = keys; self.hint = hint }
    public static let file = "widget.json"
}
/// Addresses other apps may open. They only show something. None of them can run a tool.
public enum Address: Equatable, Sendable {
    case pad, tool(UUID)
    public var url: URL { switch self { case .pad: URL(string:"tinymand://pad")!; case .tool(let id): URL(string:"tinymand://tool/" + id.uuidString)! } }
    public init?(_ url: URL) {
        guard ["tinymand","taprow"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        switch url.host()?.lowercased() {
        case "pad": self = .pad
        case "tool": guard let id = UUID(uuidString:url.lastPathComponent) else { return nil }; self = .tool(id)
        default: return nil
        }
    }
}
