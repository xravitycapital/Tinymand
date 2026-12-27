import Foundation

public enum ModeAdvice: Int, CaseIterable, Sendable {
    case inputForm, canRunQuietly, useTerminal, unknown
    public static func analyze(_ paths:[String]) -> Self { ModeAssessment.inspect(paths).kind }
    public var title: String {
        switch self {
        case .inputForm: "可用弹窗"
        case .canRunQuietly: "可后台运行"
        case .useTerminal: "保留终端"
        case .unknown: "待判断"
        }
    }
}
public enum ModeReason: Sendable {
    case oneName, service, open, endPause, secret, session, interaction, permission, missing, uncertain
    public var explanation:String {
        switch self {
        case .oneName: "只需填写一次名称。可以用输入框代替终端。"
        case .service: "发现服务启动步骤，没有发现需要键盘输入的指令。"
        case .open: "这个工具会打开页面或文件，通常可以省去终端窗口。"
        case .endPause: "只在终端里等待按键关闭，后台运行时会跳过这一步。"
        case .secret: "可能需要授权或输入敏感信息。请在原终端或系统窗口中操作。"
        case .session: "它会启动交互式命令行，需要保留终端继续对话。"
        case .interaction: "脚本可能要求按键、选择或多次输入，建议继续使用终端。"
        case .permission: "文件没有执行权限，暂时不能直接运行。请先核对来源。"
        case .missing: "文件不可用，请检查位置和访问权限。"
        case .uncertain: "没有足够线索判断它是否需要终端。可保留原方式，或在确认用途后试一次。"
        }
    }
}

public struct NamePrompt: Equatable, Sendable {
    public let label:String
    public let interpreter:String
    public let project:Bool
    public func validate(_ raw:String) throws -> String {
        let value = raw.trimmingCharacters(in:.whitespaces)
        guard value.utf8.count <= 160,
              value.range(of:#"^[\p{L}\p{N}][\p{L}\p{M}\p{N} _().（）·-]{0,63}\z"#, options:.regularExpression) != nil,
              !value.contains("..") else { throw Issue("请输入简短名称，只用文字、数字、空格和常用标点。") }
        return value
    }
    private static let bashRead = Pattern(#"^\s*read\s+(?:-r\s+)?-p\s+["']([^"'$\x60\\]{1,72})["']\s+([A-Za-z_][A-Za-z0-9_]*)\s*$"#)
    private static let zshRead = Pattern(#"^\s*read\s+(?:-r\s+)?["']([A-Za-z_][A-Za-z0-9_]*)\?([^"'$\x60\\]{1,72})["']\s*$"#)
    fileprivate static let anyRead = Pattern(#"\bread\b"#)
    private static let naming = Pattern(#"(?i)(项目名|项目简称|名称|文件名|简称|标题|\bname\b|\btitle\b)"#)
    private static let complex = Pattern(#"(?i)\b(eval|source|exec|xargs|expect|while|until|select|for|trap)\b|\b(?:ba|z)?sh\s+-c\b|\bpython[0-9.]*\s+-c\b|\x60"#)
    fileprivate static func parse(_ script:Script,code:String) -> NamePrompt? {
        let first = String(script.source.prefix(while:{ $0 != "\n" })).trimmingCharacters(in:.whitespaces)
        let pattern:Pattern, shell:String
        switch first {
        case "#!/bin/bash":
            shell = "/bin/bash"
            pattern = bashRead
        case "#!/bin/zsh","#!/bin/zsh -f":
            shell = "/bin/zsh"
            pattern = zshRead
        default: return nil
        }
        let lines = code.components(separatedBy:"\n").filter { $0.contains("read") && anyRead.found(in:$0) }
        guard lines.count == 1,let line = lines.first,
              let m = pattern.match(line),
              let labelRange = Range(m.range(at:shell == "/bin/bash" ? 1 : 2),in:line),
              let varRange = Range(m.range(at:shell == "/bin/bash" ? 2 : 1),in:line) else { return nil }
        let label = String(line[labelRange]).trimmingCharacters(in:.whitespaces)
        let variable = String(line[varRange]).uppercased()
        guard ["NAME","TITLE","PROJECT","PROJECT_NAME","FOLDER_NAME","LABEL","SHORT_NAME","FILENAME"].contains(variable),
              naming.found(in:label), !complex.found(in:code) else { return nil }
        return NamePrompt(label:label,interpreter:shell,project:label.contains("项目") || label.localizedCaseInsensitiveContains("project"))
    }
}

public struct ModeAssessment: Equatable, Sendable {
    public var kind:ModeAdvice
    public var reason:ModeReason
    public var prompt:NamePrompt?
    public init(_ kind:ModeAdvice,_ reason:ModeReason,_ prompt:NamePrompt? = nil) {
        self.kind = kind; self.reason = reason; self.prompt = prompt
    }
    public static func inspect(_ paths:[String]) -> Self {
        do { return classify(try paths.map(Script.read)) }
        catch { return Self(.unknown,.missing) }
    }
    private static let secret = Pattern(#"\b(?:sudo|su|passwd|security|askpass)\b|administrator privileges|password|passphrase|secret|token|api[_ -]?key|\bpin\b|密码|口令|验证码|令牌|密钥|私钥|助记词|\bread\s+-\w*s"#,.caseInsensitive)
    private static let session = Pattern(#"(?mi)(?:^|[;|&]\s*)(?:exec\s+)?(?:[\w./+-]+/)?(?:claude|codex|opencode|ssh|vim|nano|less|more|top|watch|tmux|screen)(?:$|\s)|\b(?:bash|zsh|sh)\s+-i\b"#)
    private static let interaction = Pattern(#"/dev/tty|\b(?:select|vared|stty|tput|fzf|dialog|expect|osascript)\b|\binput\s*\(|\b(?:Terminal|iTerm)\.app\b|按任意键|Ctrl\+C"#,.caseInsensitive)
    private static let service = Pattern(#"--open(?:\s|$)|\b(?:serve|start-server|http\.server|launchctl|uvicorn|start-local-server|start_server)\b"#,.caseInsensitive)
    private static let opening = Pattern(#"(?m)(?:^|\s)(?:/usr/bin/)?open\s|\bwebbrowser\.open\b"#,.caseInsensitive)
    public static func classify(_ files:[Script]) -> Self {
        guard !files.isEmpty else { return Self(.unknown,.missing) }
        var suggestion = Self(.canRunQuietly,.open)
        var unrecognized = false
        for file in files {
            let lines = file.source.split(separator:"\n").map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.hasPrefix("#") }
            let code = lines.joined(separator:"\n")
            let commands = lines.filter { !$0.hasPrefix("echo ") && !$0.hasPrefix("print ") && !$0.hasPrefix("printf ") }.joined(separator:"\n")
            let plain = Script.visible(code)
            if secret.found(in:plain) {
                return Self(.useTerminal,.secret)
            }
            if session.found(in:Script.visible(commands)) {
                return Self(.useTerminal,.session)
            }
            if interaction.found(in:plain) {
                return Self(.useTerminal,.interaction)
            }
            if files.count == 1,let prompt = NamePrompt.parse(file,code:code) { return Self(.inputForm,.oneName,prompt) }
            let reads = lines.filter { $0.contains("read") && NamePrompt.anyRead.found(in:$0) }
            let gated = reads.filter { $0.hasPrefix("if [[ -t 0 && -t 1 ]]; then read ") && $0.contains("按回车关闭") && $0.hasSuffix("; fi") }
            let redirected = reads.filter { $0.hasPrefix("read ") && $0.contains("<<<") }
            let onlyGated = gated.count == 1 && reads.count == gated.count + redirected.count
            if (file.interactive || !reads.isEmpty) && !onlyGated { return Self(.useTerminal,.interaction) }
            if onlyGated && file.executable { suggestion = Self(.canRunQuietly,.endPause); continue }
            if !file.executable { return Self(.unknown,.permission) }
            if service.found(in:code) {
                suggestion = Self(.canRunQuietly,.service)
            } else if !opening.found(in:code) { unrecognized = true }
        }
        return unrecognized ? Self(.unknown,.uncertain) : suggestion
    }
}

public extension Tool {
    func inputPrompt(_ files:[Script]) -> NamePrompt? {
        guard isScript, !isService, files.count == 1, files[0].path == path else { return nil }
        let url = URL(fileURLWithPath:path)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath:path),
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let metadata = try? url.resourceValues(forKeys:[.quarantinePropertiesKey]),
              metadata.quarantineProperties == nil else { return nil }
        return ModeAssessment.classify(files).prompt
    }
    func mayTryBackground(_ files:[Script]) -> Bool {
        isScript && mode == .terminal && !isService && files.count == 1 && files[0].executable &&
            files[0].path == path && ModeAssessment.classify(files).reason == .uncertain
    }
}
