import Foundation
import CryptoKit

/// The assistant produces one readable script. A folder is accepted only if
/// its top level contains exactly one supported script. Nothing runs on import.
public struct MakerCandidate:Sendable {
    public let tool:Tool
    public let existing:Bool
    public let digest:String
    public static func eligible(_ item:Tool) -> Bool {
        item.isScript && !item.isService && !item.isArchived && item.mode != .form
    }
    public init(_ url:URL, in library:Catalog) throws {
        let fm = FileManager.default
        let bad = Issue("请选择一个脚本文件")
        guard url.isFileURL else { throw bad }
        var file = url.standardizedFileURL
        let info = try file.resourceValues(forKeys:[.isSymbolicLinkKey,.isAliasFileKey,.isDirectoryKey,.isPackageKey,.volumeIsLocalKey])
        guard info.isSymbolicLink != true, info.isAliasFile != true, info.isPackage != true, info.volumeIsLocal == true else { throw bad }
        if info.isDirectory == true {
            let files = try fm.contentsOfDirectory(at:file,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
                .filter { Script.extensions.contains($0.pathExtension.lowercased()) }
            guard files.count == 1 else { throw bad }
            file = files[0].standardizedFileURL
        }
        // Directory enumeration and an open panel can spell the same path
        // differently (for example /private/var and /var on macOS).
        file = URL(fileURLWithPath:file.path,isDirectory:false).standardizedFileURL
        guard Script.extensions.contains(file.pathExtension.lowercased()) else { throw bad }
        let script = try Script.read(file.path)
        digest = script.digest
        if let prior = library.items.first(where:{ tool in
            tool.isScript && tool.files.contains { URL(fileURLWithPath:$0,isDirectory:false).standardizedFileURL.path == file.path }
        }) {
            guard Self.eligible(prior) else { throw bad }
            existing = true; tool = prior; return
        }
        var item = Tool(path:file.path, title:Script.declaredTitle(script.source),
                        mode:script.interactive || file.pathExtension.lowercased()=="command" ? .terminal : .managed)
        let output = ResultLocation(path:file.deletingLastPathComponent().appendingPathComponent("Reports").path,kind:.folder)
        if script.source.contains("TINYMAND_RESULT_FILE") && script.source.contains("TINYMAND_RESULT_DIR") && output.available {
            item.resultLocation=output; item.reportsResult=true
        }
        tool=item; existing=false
    }
    public func importing(into catalog:Catalog) throws -> Catalog {
        let next=try Self(URL(fileURLWithPath:tool.path),in:catalog)
        guard existing==next.existing, digest==next.digest, next.tool.resultLocation==tool.resultLocation,
              next.tool.reportsResult==tool.reportsResult, !existing || next.tool.id==tool.id else {
            throw Issue("文件或配置已变更，请重新审核。")
        }
        if existing { return catalog }
        var draft=catalog
        guard draft.insert([tool],manual:true)==1 else { throw Issue("这个工具已经在列表里") }
        draft.pin([tool.id])
        draft.needsWelcome=nil
        return draft
    }
}

public extension Tool {
    /// Only the runner can attach this snapshot to a new successful history row.
    /// Old rows, commands handed to Terminal and service liveness are not proof.
    var makerStamp:String? {
        guard MakerCandidate.eligible(self), let hash=approved[path] else { return nil }
        let fields=[id.uuidString,path,hash,mode.rawValue,resultLocation?.kind.rawValue ?? "",
                    resultLocation?.path ?? "",reportsResult == true ? "yes" : "no"]
        return SHA256.hash(data:Data(fields.joined(separator:"\0").utf8)).map { String(format:"%02x",$0) }.joined()
    }
    func testedRun(in catalog:Catalog) -> Record? {
        guard let stamp=makerStamp, let current=catalog.items.first(where:{$0.id==id}),
              current.makerStamp==stamp, let latest=catalog.history.first(where:{$0.tool==id && $0.action == .start}),
              latest.outcome == .success,latest.testStamp==stamp,(try? Script.verified(self)) != nil else { return nil }
        guard let destination=resultLocation else { return latest }
        let output=latest.outputState(for:self)
        if output.file != nil || (output.state == .folder && destination.available && reportsResult != true) { return latest }
        if output.state == .unchanged, let name=latest.runFile?.name, catalog.history.contains(where:{
            $0.tool==id && $0.testStamp==stamp && $0.runFile?.name==name && $0.outputState(for:self).file != nil
        }) { return latest }
        return nil
    }
}

public struct SharedTool:Equatable,Sendable {
    public static let board = URL(string:"https://github.com/xravitycapital/Tinymand/discussions/categories/show-and-tell")!
    public let runID:UUID
    public let title:String
    public let body:String
    public let withSource:Bool
    public var browserURL:URL {
        var url=URLComponents(string:"https://github.com/xravitycapital/Tinymand/discussions/new")!
        url.queryItems=[URLQueryItem(name:"category",value:"show-and-tell"),URLQueryItem(name:"title",value:title)]
        url.percentEncodedQuery=url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        let titleOnly = url.url!
        guard !withSource else { return titleOnly }
        url.queryItems?.append(URLQueryItem(name:"body",value:body))
        // Encode literal + characters, which a web form may otherwise treat as spaces.
        url.percentEncodedQuery=url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let full=url.url, full.absoluteString.utf8.count<=1700 else { return titleOnly }
        return full
    }
    public static func safe(_ text:String,script:Bool=false) -> Bool {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, text.utf8.count <= 24576,
              !text.unicodeScalars.contains(where:{ $0.properties.generalCategory == .control && ![9,10,13].contains($0.value) }),
              ToolKit.portable(text),
              text.range(of:#"(?i)[a-z]:[\\/]|\\\\[\w.]+\\|~/|/tmp/|/private/|[\x{200b}-\x{200f}\x{FEFF}]|https?://\S+[?@]|(?:\d[\s-]?){11,}|authorization\s*:|bearer\s+\S+"#,options:.regularExpression)==nil else { return false }
        if !script && (text.rangeOfCharacter(from:CharacterSet(charactersIn:"@<>[]\u{60}\\")) != nil ||
            text.range(of:#"(?i)(?:^|\s)/\S|://|www\.|\b[\w.-]+\.(com|org|net|xyz|io|dev|cn)\b"#,options:.regularExpression) != nil) { return false }
        return true
    }
    public init(item:Tool,catalog:Catalog,name:String,example:String,includeCode:Bool,
                localized:(String)->String = {$0}) throws {
        guard let record=item.testedRun(in:catalog) else { throw Issue("请先试运行当前版本") }
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let demo=example.trimmingCharacters(in:.whitespacesAndNewlines)
        guard clean.utf16.count <= 72, demo.utf16.count<=800, !clean.contains(where:\.isNewline),
              Self.safe(clean),Self.safe(demo) else { throw Issue("请移除私人信息或敏感内容") }
        title="[Mac] "+clean
        var text=localized("我用它解决了什么")+"\n\n"+demo.components(separatedBy:.newlines).map {"> "+$0}.joined(separator:"\n")
        text+="\n\n"+localized("已在本机试用")+" · Mac · Tinymand"
        if includeCode {
            let code=try Script.verified(item)[0].source.replacingOccurrences(of:"\r\n",with:"\n")
            let fence=String(repeating:"\u{60}",count:3)
            guard Self.safe(code,script:true),!code.contains(fence),!code.contains("\r") else { throw Issue("无法附带源码，请只分享做法") }
            let ext=URL(fileURLWithPath:item.path).pathExtension.lowercased()
            guard Script.extensions.contains(ext) else { throw Issue("无法附带源码，请只分享做法") }
            text+="\n\n"+localized("请先核对源码，用副本测试")+" · Tool."+ext+"\n\n"+fence+"sh\n"+code+"\n"+fence
        }
        runID=record.id;body=text;withSource=includeCode
    }
}
