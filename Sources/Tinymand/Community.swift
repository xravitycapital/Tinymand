import Foundation
import HubCore

/// The destination is fixed. Neither prompts nor file contents can change it.
enum Community {
    static let repo="R_kgDOWjxTQg", category="DIC_kwDOWjxTQs4DO3Eq"
    static var executable:URL? {
        ["/opt/homebrew/bin/gh","/usr/local/bin/gh","/opt/local/bin/gh"].first {
            FileManager.default.isExecutableFile(atPath:$0)
        }.map { URL(fileURLWithPath:$0) }
    }
    static func request(_ post:SharedTool? = nil) throws -> Data {
        guard let post else { return try JSONSerialization.data(withJSONObject:["query":"query { viewer { login } }"]) }
        let input=["repositoryId":repo,"categoryId":category,"title":post.title,"body":post.body]
        return try JSONSerialization.data(withJSONObject:[
            "query":"mutation($input:CreateDiscussionInput!){createDiscussion(input:$input){discussion{url}}}",
            "variables":["input":input]
        ] as [String:Any])
    }
    static func response(_ data:Data,viewer:Bool) throws -> String {
        let invalid=Issue("请先到社区核对，避免重复发布。")
        guard data.count<=32768, let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              root["errors"]==nil,var fields=root["data"] as? [String:Any] else { throw invalid }
        for field in viewer ? ["viewer"] : ["createDiscussion","discussion"] {
            guard let nested=fields[field] as? [String:Any] else { throw invalid }
            fields=nested
        }
        let rule = viewer ? #"^[A-Za-z0-9-]{1,39}\z"# : #"^https://github\.com/xravitycapital/Tinymand/discussions/[1-9][0-9]*\z"#
        guard let value=fields[viewer ? "login" : "url"] as? String,
              value.range(of:rule,options:.regularExpression) != nil else { throw invalid }
        return value
    }
    static func send(_ payload:Data) async throws -> Data {
        guard let cli=executable else { throw Issue("请使用浏览器发布。") }
        return try await Task.detached(priority:.userInitiated) {
            let process=Process(), input=Pipe(), output=Pipe()
            process.executableURL=cli
            process.currentDirectoryURL=cli.deletingLastPathComponent()
            process.arguments=["api","graphql","--hostname","github.com","--input","-"]
            process.environment=["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin",
                                 "GH_NO_UPDATE_NOTIFIER":"1","GH_PROMPT_DISABLED":"1"]
            process.standardInput=input; process.standardOutput=output; process.standardError=FileHandle.nullDevice
            try process.run()
            DispatchQueue.global().asyncAfter(deadline:.now()+25) { if process.isRunning { process.terminate() } }
            defer { if process.isRunning { process.terminate() } }
            do { try input.fileHandleForWriting.write(contentsOf:payload) }
            catch { try? input.fileHandleForWriting.close(); throw error }
            try input.fileHandleForWriting.close()
            let bytes=try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            guard process.terminationStatus==0 else { throw Issue("请使用浏览器发布。") }
            return bytes
        }.value
    }
}

@MainActor final class CommunityDelivery {
    private(set) var attempts=Set<UUID>()
    private(set) var links=[UUID:URL]()
    private(set) var sending=false
    var browserDrafts=Set<UUID>()

    func publish(_ preview:SharedTool,account:String,recheck:() throws -> SharedTool,
                 transport:(Data) async throws -> Data) async throws -> URL {
        guard !sending,!attempts.contains(preview.runID),!browserDrafts.contains(preview.runID) else {
            throw Issue("请先到社区核对，避免重复发布。")
        }
        sending=true
        defer { sending=false }
        let who=try await transport(Community.request())
        guard try Community.response(who,viewer:true)==account,try recheck()==preview else {
            throw Issue("请先试运行当前版本")
        }
        attempts.insert(preview.runID)
        let received=try await transport(Community.request(preview))
        guard let url=URL(string:try Community.response(received,viewer:false)) else { throw Issue("请先到社区核对，避免重复发布。") }
        links[preview.runID]=url
        return url
    }
}
