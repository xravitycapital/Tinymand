import Foundation
import CryptoKit

public struct Issue: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}
public struct Script: Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let source: String
    public let digest: String
    public let executable: Bool
    public let risks: [String]
    public let interactive: Bool
    public let summary: String
    public static let extensions = ["command", "sh", "zsh", "bash"]
    private static let shebang = Pattern(#"^#![ \t]*(?:/(?:usr/)?bin/(?:ba|z|k)?sh|/usr/bin/env[ \t]+(?:ba|z|k)?sh)(?:[ \t\r\n]|$)"#)
    private static let asksForKeys = Pattern(#"(?m)^\s*read\s|/dev/tty|Ctrl\+C|按任意键|按回车|\bsudo\b"#,.caseInsensitive)
    private static let riskRules: [(String,Pattern)] = [
        ("提权", #"\b(sudo|osascript|doas)\b"#),
        ("删除或覆盖", #"\b(rm|rmdir|unlink|shred|dd|diskutil|truncate|wipefs)\b"#),
        ("安装或修改权限", #"\b(chmod|chown|installer|install|xattr)\b|安装"#),
        ("控制服务或进程", #"\b(kill|killall|pkill|launchctl|shutdown|reboot)\b"#),
        ("下载或动态执行", #"\b(curl|wget|eval)\b"#),
        ("不可见控制字符", #"[\x{202a}-\x{202e}\x{2066}-\x{2069}\x{200b}]"#)
    ].map { ($0,Pattern($1,.caseInsensitive)) }
    /// The text without combining marks, format characters and other things that do not show.
    static func visible(_ text: String) -> String {
        func hidden(_ c: Unicode.Scalar) -> Bool {
            c.value > 0xA0 && [.format,.nonspacingMark,.enclosingMark].contains(c.properties.generalCategory)
        }
        guard text.unicodeScalars.contains(where:hidden) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { !hidden($0) }))
    }
    public static func read(_ path: String) throws -> Script {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        guard path.hasPrefix("/"), !path.contains("\n"), !path.contains("\r"),
              url.pathExtension.isEmpty || extensions.contains(url.pathExtension.lowercased()) else { throw Issue("不支持的脚本路径：\(name)") }
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw Issue("仅支持普通文件，不能使用替身或符号链接。") }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 1024 * 1024
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard !data.isEmpty, data.count <= limit, !data.contains(0), let source = String(data: data, encoding: .utf8) else {
            throw Issue("\(name) 必须是 1 MB 以内的非空 UTF-8 文本。")
        }
        if url.pathExtension.isEmpty {
            let head = source.prefix(128)
            guard shebang.found(in:String(head)) else { throw Issue("无扩展名的文件必须以 Shell 解释器声明开头。") }
        }
        return describe(path:path,source:source,executable:FileManager.default.isExecutableFile(atPath:path))
    }
    /// Display hints are never proof of origin. Only a short declaration in
    /// the leading comment block can replace a filename.
    static func declaredTitle(_ source:String) -> String? {
        for raw in source.split(separator:"\n").prefix(40) {
            let line = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            if line.isEmpty { continue }
            guard line.hasPrefix("#") else { break }
            guard let prefix = line.range(of:#"(?i)^#\s*(?:title|名称|标题)\s*[:：]\s*"#,options:.regularExpression) else { continue }
            let value = String(line[prefix.upperBound...])
            guard value.range(of:#"^[\p{L}\p{N} _·-]{2,48}$"#,options:.regularExpression) != nil,
                  value.range(of:#"(?i)password|token|secret|api.?key|密钥|密码|sk-|ghp_|[a-z0-9]{20}"#,options:.regularExpression) == nil else { return nil }
            return value
        }
        return nil
    }
    /// Apply the same static checks to an attachment before it is written to disk.
    static func describe(path:String,source:String,executable:Bool) -> Script {
        let url = URL(fileURLWithPath:path)
        // Invisible characters must not hide a command, so both forms are checked.
        let texts = Set([source,visible(source)])
        let risks = riskRules.compactMap { label, pattern in texts.contains(where:pattern.found) ? label : nil }
        let interactive = url.pathExtension.isEmpty || texts.contains(where:asksForKeys.found)
        let line = source.split(separator: "\n").prefix(10).first {
            $0.hasPrefix("# ") && $0.count > 5 && $0.count < 110 &&
            $0.range(of:#"(?i)^#\s*(?:title|名称|标题)\s*[:：]|password|token|secret|api.?key|密钥|密码|sk-|ghp_|[a-z0-9]{24}"#,options:.regularExpression) == nil
        }
        return Script(path: path, source: source, digest: SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined(),
                      executable: executable, risks: risks, interactive: interactive,
                      summary: line.map { String($0.dropFirst(2)) } ?? "")
    }
    public static func verified(_ tool: Tool) throws -> [Script] {
        guard tool.isScript, tool.action == nil || tool.action?.version == 1 else { throw Issue("Invalid script type") }
        let scripts = try tool.files.map(read)
        guard tool.trusts(scripts) else { throw Issue("文件还没确认，或内容变了，请重新确认。") }
        if tool.mode == .form {
            guard tool.inputPrompt(scripts) != nil else { throw Issue("无法确认弹窗输入格式，请保留原方式。") }
            return scripts
        }
        guard scripts.allSatisfy(\.executable) else { throw Issue("脚本没有执行权限，请在访达中核实文件权限。") }
        return scripts
    }
}
