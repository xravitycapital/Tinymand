import Foundation
import HubCore

/// Only inspect known locations. No shell, PATH lookup, login check or process at discovery time.
struct AssistantClient: Equatable, Sendable {
    let provider:String
    let executable:URL
    let inode:UInt64
    let modified:Date
    var profile:AIProfile?=nil
    var displayName:String {
        if let profile {return profile.display+" · "+profile.model}
        return provider == "Claude" ? "Claude Code" : "Codex CLI"
    }
    var destination:String {profile?.endpoint ?? executable.path}

    static func find(_ provider:String) -> Self? {
        let name:String
        switch provider {
        case "Codex": name="codex"
        case "Claude": name="claude"
        default: return nil
        }
        let home=NSHomeDirectory()
        var paths=["/opt/homebrew/bin","/usr/local/bin","/opt/local/bin",home+"/.local/bin",home+"/.npm-global/bin"].map{$0+"/"+name}
        if provider=="Codex" {
            for directory in ["/Applications",home+"/Applications"] {
                paths += [directory+"/Codex.app/Contents/Resources/codex",
                          directory+"/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"]
            }
        }
        return locate(provider,paths:paths)
    }

    static func locate(_ provider:String,paths:[String]) -> Self? {
        let fs=FileManager.default
        for path in paths {
            let url=URL(fileURLWithPath:path).resolvingSymlinksInPath()
            guard fs.isExecutableFile(atPath:url.path),
                  let props=try? fs.attributesOfItem(atPath:url.path),
                  props[.type] as? FileAttributeType == .typeRegular,
                  let mode=props[.posixPermissions] as? NSNumber,mode.intValue & 2 == 0,
                  let owner=props[.ownerAccountID] as? NSNumber,[0,getuid()].contains(owner.uint32Value),
                  let inode=props[.systemFileNumber] as? NSNumber,let date=props[.modificationDate] as? Date,
                  (try? url.resourceValues(forKeys:[.volumeIsLocalKey]))?.volumeIsLocal==true else {continue}
            return Self(provider:provider,executable:url,inode:inode.uint64Value,modified:date)
        }
        return nil
    }

    static var offline:Issue {Issue("请检查 AI 登录和版本，或使用复制方式。")}
    func arguments(schema:URL)->[String] {
        if provider=="Claude" {
            return ["-p","--output-format","json","--tools","","--permission-mode","dontAsk",
                    "--no-session-persistence","--strict-mcp-config","--disable-slash-commands","--no-chrome",
                    "--setting-sources","","--settings",#"{"disableAllHooks":true,"autoMemoryEnabled":false}"#]
        }
        var args=["exec","--sandbox","read-only","--skip-git-repo-check","--ephemeral","--ignore-user-config",
                  "-c","project_doc_max_bytes=0","-c","web_search=\"disabled\"","-c","memories.use_memories=false"]
        for key in ["shell_tool","unified_exec","shell_snapshot","hooks","apps","plugins","multi_agent","image_generation","view_image","code_mode"] {
            args += ["-c","features."+key+"=false"]
        }
        return args+["--output-schema",schema.path,"-"]
    }
    func unwrap(_ bytes:Data)throws -> Data {
        guard provider=="Claude" else {return bytes}
        struct Envelope:Decodable {let type:String, is_error:Bool, result:String}
        guard let e=try? JSONDecoder().decode(Envelope.self,from:bytes),e.type=="result",!e.is_error else {throw Self.offline}
        return Data(e.result.utf8)
    }

    enum Access:Sendable {case login, status}
    func authorize(_ access:Access) async throws {
        guard profile==nil,Self.find(provider)==self else {throw Self.offline}
        let job=AssistantJob()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            _ = try await Task.detached {try job.run(self,.init(making:false,text:""),access:access)}.value
        } onCancel:{job.stop()}
    }
    func send(_ request:AssistantRequest) async throws -> Data {
        guard Self.find(provider)==self else {throw Self.offline}
        let job=AssistantJob()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await Task.detached(priority:.userInitiated) {
                try job.run(self,request)
            }.value
        } onCancel:{job.stop()}
    }
}

/// A single short-lived process. Pipe the reviewed request on stdin. Never log stdout or stderr.
final class AssistantJob:@unchecked Sendable {
    private let process=Process()
    private let lock=NSLock()
    private var stopped=false
    func stop() {
        lock.lock()
        stopped=true
        if process.isRunning {
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline:.now()+2) { [process] in
                if process.isRunning {kill(process.processIdentifier,SIGKILL)}
            }
        }
        lock.unlock()
    }
    func run(_ client:AssistantClient,_ request:AssistantRequest,access:AssistantClient.Access?=nil)throws ->Data {
        let fs=FileManager.default
        let dir=fs.temporaryDirectory.appendingPathComponent("TinymandAI-"+UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fs.removeItem(at:dir)}
        let schema=dir.appendingPathComponent("reply.json")
        if client.provider=="Codex" {try Data(request.schema.utf8).write(to:schema,options:.withoutOverwriting)}
        let input=Pipe(), output=Pipe()
        process.executableURL=client.executable
        process.currentDirectoryURL=dir
        if let access {
            process.arguments=client.provider=="Claude" ? ["auth",access == .status ? "status":"login"] : (access == .status ? ["login","status"]:["login"])
        } else {process.arguments=client.arguments(schema:schema)}
        process.environment=["HOME":NSHomeDirectory(),"USER":NSUserName(),"LANG":"en_US.UTF-8",
                             "PATH":"/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:/opt/local/bin",
                             "TMPDIR":dir.path,"DISABLE_AUTOUPDATER":"1","CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC":"1",
                             "CLAUDE_CODE_DISABLE_AUTO_MEMORY":"1","CLAUDE_CODE_DISABLE_CLAUDE_MDS":"1"]
        process.standardInput=input;process.standardOutput=access == nil ? output:FileHandle.nullDevice;process.standardError=FileHandle.nullDevice
        lock.lock()
        if stopped {lock.unlock();throw CancellationError()}
        do {try process.run()} catch {lock.unlock();throw AssistantClient.offline}
        lock.unlock()
        defer { if process.isRunning {stop()} }
        DispatchQueue.global().asyncAfter(deadline:.now()+180) { [weak self] in self?.stop() }
        _ = fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf:Data(request.text.utf8))
            try? input.fileHandleForWriting.close()
        }
        if access != nil {
            process.waitUntilExit()
            guard process.terminationStatus==0 else {throw AssistantClient.offline}
            return Data()
        }
        var bytes=Data()
        while let chunk=try output.fileHandleForReading.read(upToCount:16384), !chunk.isEmpty {
            guard bytes.count+chunk.count<=524288 else { throw AssistantRequest.invalid }
            bytes.append(chunk)
        }
        process.waitUntilExit()
        lock.lock();let canceled=stopped;lock.unlock()
        guard !canceled,process.terminationStatus==0 else {throw AssistantClient.offline}
        return try client.unwrap(bytes)
    }
}
