import Foundation
import HubCore
import Security
import CryptoKit

/// The API key is never part of this value, the catalog, the interview or a backup.
struct AIProfile:Codable,Equatable,Sendable {
    enum Format:String,Codable,CaseIterable,Sendable {
        case chat="Chat Completions", responses="Responses", messages="Messages"
        var suffix:String {switch self {case .chat:"/chat/completions";case .responses:"/responses";case .messages:"/messages"}}
    }
    let id:String
    var base:String, model:String
    var format:Format
    var remembered=false
    init(_ id:String,_ base:String="",_ model:String="",_ format:Format = .chat) {
        self.id=id;self.base=base;self.model=model;self.format=format
    }
    static let choices:[Self]=[
        .init("Codex"),.init("Claude"),
        .init("OpenAI","https://api.openai.com/v1","gpt-5-mini",.responses),
        .init("Claude API","https://api.anthropic.com/v1","claude-haiku-5-5",.messages),
        .init("DeepSeek","https://api.deepseek.com/v1","deepseek-flash"),
        .init("Gemini","https://generativelanguage.googleapis.com/v1beta/openai","gemini-3.6-flash"),
        .init("OpenRouter","https://openrouter.ai/api/v1","openai/gpt-5-mini"),
        .init("Qwen","","qwen-plus"),
        .init("Ollama","http://127.0.0.1:11434/v1"),
        .init("LM Studio","http://127.0.0.1:1234/v1"),
        .init("Custom")
    ]
    static func preset(_ id:String)->Self? {choices.first{$0.id==id}}
    var cli:Bool { id=="Codex" || id=="Claude" }
    var editable:Bool { id=="Custom" || id=="Qwen" }
    var local:Bool { id=="Ollama" || id=="LM Studio" }
    var display:String {
        switch id {
        case "Codex": "Codex CLI"
        case "Claude": "Claude Code"
        case "Custom": L("自定义 API")
        default: id
        }
    }
    var guide:URL? {
        let url:String
        switch id {
        case "Codex":url="https://developers.openai.com/codex/quickstart/"
        case "Claude":url="https://code.claude.com/docs/en/quickstart"
        case "OpenAI":url="https://platform.openai.com/api-keys"
        case "Claude API":url="https://platform.claude.com/settings/keys"
        case "Gemini":url="https://aistudio.google.com/apikey"
        case "DeepSeek":url="https://platform.deepseek.com/api_keys"
        case "OpenRouter":url="https://openrouter.ai/settings/keys"
        case "Qwen":url="https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope"
        case "Ollama":url="https://ollama.com/download"
        case "LM Studio":url="https://lmstudio.ai/docs/developer/core/server"
        default:return nil
        }
        return URL(string:url)
    }
    var endpoint:String { base+format.suffix }
    var secretID:String {
        SHA256.hash(data:Data([id,base,format.rawValue].joined(separator:"\n").utf8)).map{String(format:"%02x",$0)}.joined()
    }
    var needsKey:Bool { !cli && !local && id != "Custom" }
    static func modelOK(_ name:String)->Bool {
        !name.isEmpty && name.utf8.count<=180 && name.range(of:#"^[a-zA-Z0-9_][a-zA-Z0-9_.:/+@-]*\z"#,options:.regularExpression) != nil &&
            !name.hasPrefix("sk-") && !name.hasPrefix("AIza")
    }
    func checked(list:Bool=false)throws ->Self {
        let bad=Issue("检查服务地址。仅本机可使用 HTTP。")
        guard let original=Self.preset(id) else {throw bad}
        if cli {return original}
        guard editable || base==original.base, id=="Custom" || format==original.format else {throw bad}
        var s=self
        s.model=model.trimmingCharacters(in:.whitespacesAndNewlines)
        if !list && !Self.modelOK(s.model) {throw Issue("请选择或填写模型")}
        var raw=base.trimmingCharacters(in:.whitespacesAndNewlines)
        guard raw.utf8.count<=512,raw.range(of:#"^https?://[a-zA-Z0-9.\-]+(:[0-9]{1,5})?(/[a-zA-Z0-9_./~-]*)?\z"#,options:.regularExpression) != nil,
              var c=URLComponents(string:raw),let host=c.host?.lowercased(),!host.isEmpty,!host.hasSuffix("."),
              c.port.map({(1...65535).contains($0)}) ?? true,
              !c.path.split(separator:"/").contains(where:{$0=="." || $0==".."}),
              !raw.contains("/sk-"),!raw.contains("/AIza") else {throw bad}
        let loop=host=="127.0.0.1" || host=="localhost"
        guard c.scheme=="https" || loop else {throw bad}
        if id=="Qwen", !host.hasSuffix(".aliyuncs.com") && host != "dashscope.aliyuncs.com" {throw bad}
        c.host=(loop && c.scheme=="http") ? "127.0.0.1":host
        raw=c.path
        while raw.last=="/" {raw.removeLast()}
        if raw.hasSuffix(format.suffix) {raw.removeLast(format.suffix.count)}
        c.path=raw.isEmpty ? "/v1":raw
        guard let normalized=c.string, c.url != nil else {throw bad}
        s.base=normalized
        return s
    }
}

/// Store only destination-bound tokens in the device's login keychain.
struct AIKeychain {
    let service:String
    func query(_ id:String)->[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:id,
         kSecAttrSynchronizable as String:false]
    }
    func read(_ id:String)throws->String? {
        var q=query(id);q[kSecReturnData as String]=true
        var result:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let bytes=result as? Data,let value=String(data:bytes,encoding:.utf8) else {throw Issue("无法保存密钥，请取消记住后重试。")}
        return value
    }
    func write(_ id:String,_ secret:String?) throws {
        let q=query(id)
        var status:OSStatus
        if let secret {
            let value=[kSecValueData as String:Data(secret.utf8)]
            status=SecItemUpdate(q as CFDictionary,value as CFDictionary)
            if status==errSecItemNotFound {
                var attributes=q.merging(value){_,new in new}
                attributes[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                status=SecItemAdd(attributes as CFDictionary,nil)
            }
        } else {
            status=SecItemDelete(q as CFDictionary)
            if status==errSecItemNotFound {return}
        }
        guard status==errSecSuccess else {throw Issue("无法保存密钥，请取消记住后重试。")}
    }
}

@MainActor final class AIConnections {
    private struct Settings:Codable {
        var active:String?
        var items=[String:AIProfile]()
    }
    private var settings=Settings()
    private let file:URL
    private let vault:AIKeychain?
    private var ephemeral=[String:String]()
    init(folder:URL,system:Bool) {
        file=folder.appendingPathComponent("AIConnections.json")
        vault=system ? AIKeychain(service:(Bundle.main.bundleIdentifier ?? "xyz.xravity.taprow")+".assistants"):nil
        if let info=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
           info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? Int.max)<32768,
           let bytes=try? Data(contentsOf:file),let value=try? JSONDecoder().decode(Settings.self,from:bytes) {
            settings=value
        }
    }
    var active:String? { settings.active.flatMap{AIProfile.preset($0)?.id} }
    func entry(_ id:String)->AIProfile {
        if let p=settings.items[id],id==p.id,let valid=try? p.checked(){return valid}
        return AIProfile.preset(id) ?? .init("Codex")
    }
    func hasKey(_ p:AIProfile)->Bool {
        guard let known=settings.items[p.id],known.secretID==p.secretID else {return false}
        return known.remembered || ephemeral[p.secretID] != nil
    }
    func key(_ p:AIProfile,input:String="")throws->String {
        var key=input.trimmingCharacters(in:.whitespacesAndNewlines)
        if key.isEmpty && hasKey(p) {
            key=try ephemeral[p.secretID] ?? vault?.read(p.secretID) ?? ""
        }
        guard (!p.needsKey || !key.isEmpty),key.utf8.count<=2048,key.utf8.allSatisfy({(33...126).contains($0)}) else {throw Issue("检查 API 密钥或账号权限。")}
        return key
    }
    private func persist(_ next:Settings)throws {
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(next).write(to:file,options:.atomic)
        settings=next
    }
    func save(_ draft:AIProfile,input:String,remember:Bool)throws {
        var p=try draft.checked()
        let old=settings.items[p.id]
        let value=p.cli ? "" : try key(p,input:input)
        guard value.isEmpty || (!p.base.contains(value) && !p.model.contains(value)) else {throw Issue("请移除私人信息或敏感内容")}
        p.remembered=remember && !value.isEmpty && vault != nil
        if p.remembered {try vault?.write(p.secretID,value)}
        if let old,old.secretID != p.secretID || !p.remembered {
            if old.remembered {try vault?.write(old.secretID,nil)}
            ephemeral[old.secretID]=nil
        }
        var next=settings;next.active=p.id;next.items[p.id]=p
        try persist(next)
        ephemeral[p.secretID]=p.remembered || value.isEmpty ? nil:value
    }
    func forget(_ id:String)throws {
        guard let old=settings.items[id] else {return}
        if old.remembered {try vault?.write(old.secretID,nil)}
        ephemeral[old.secretID]=nil
        var next=settings;next.items[id]=nil
        if next.active==id {next.active=nil}
        try persist(next)
    }
    func client(_ id:String)->AssistantClient? {
        let p=entry(id)
        if p.cli {return AssistantClient.find(id)}
        guard let profile=try? p.checked(),!p.needsKey || hasKey(p) else {return nil}
        return AssistantClient(provider:id,executable:URL(fileURLWithPath:"/"),inode:0,modified:.distantPast,profile:profile)
    }
}
