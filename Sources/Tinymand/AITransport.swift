import Foundation
import HubCore

/// A service cannot redirect a private request (or Authorization) to a second URL.
final class AITransport:NSObject,URLSessionTaskDelegate,Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    static func make(_ profile:AIProfile,_ key:String,_ request:AssistantRequest?)throws->URLRequest {
        let p=try profile.checked(list:request==nil)
        guard let url=URL(string:request==nil ? p.base+"/models":p.endpoint),
              !p.needsKey || !key.isEmpty, key.utf8.count<=2048,key.utf8.allSatisfy({(33...126).contains($0)}) else {
            throw Issue("检查 API 密钥或账号权限。")
        }
        var http=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:request==nil ? 20:160)
        http.setValue("application/json",forHTTPHeaderField:"Accept")
        if p.format == .messages {
            http.setValue("2023-06-01",forHTTPHeaderField:"anthropic-version")
            if !key.isEmpty {http.setValue(key,forHTTPHeaderField:"x-api-key")}
        } else if !key.isEmpty {http.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")}
        guard let request else {return http}
        http.httpMethod="POST"
        http.setValue("application/json",forHTTPHeaderField:"Content-Type")
        var body:[String:Any]=["model":p.model]
        if p.format == .responses {
            body["input"]=request.text
            body["store"]=false
        } else {
            body["messages"]=[["role":"user","content":request.text]]
            if p.format == .messages {body["max_tokens"]=request.making ? 8192:2048}
        }
        http.httpBody=try JSONSerialization.data(withJSONObject:body)
        return http
    }
    static func check(_ code:Int)throws {
        switch code {
        case 200...299:return
        case 401,403: throw Issue("检查 API 密钥或账号权限。")
        case 402,429: throw Issue("请检查额度或稍后再试。")
        default:throw Issue("连接失败，请核对地址、模型或本机服务。")
        }
    }
    func fetch(_ http:URLRequest)async throws->Data {
        let conf=URLSessionConfiguration.ephemeral
        conf.httpCookieStorage=nil;conf.urlCredentialStorage=nil;conf.urlCache=nil
        conf.httpShouldSetCookies=false;conf.timeoutIntervalForResource=http.timeoutInterval
        if http.url?.host=="127.0.0.1" {conf.connectionProxyDictionary=[:]}
        let session=URLSession(configuration:conf,delegate:self,delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        do {
            try Task.checkCancellation()
            let (bytes,response)=try await session.bytes(for:http)
            guard let response=response as? HTTPURLResponse,response.url==http.url else {throw URLError(.badServerResponse)}
            try Self.check(response.statusCode)
            guard response.expectedContentLength<=1048576 else {throw AssistantRequest.invalid}
            var data=Data()
            for try await byte in bytes {
                guard data.count<1048576 else {throw AssistantRequest.invalid}
                data.append(byte)
            }
            try Task.checkCancellation()
            return data
        } catch let issue as Issue {throw issue}
        catch {throw Issue("连接失败，请核对地址、模型或本机服务。")}
    }
    static func models(_ data:Data)throws->[String] {
        guard let doc=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let rows=doc["data"] as? [[String:Any]] else {throw Issue("请选择或填写模型")}
        var seen=Set<String>()
        let values=rows.compactMap{$0["id"] as? String}.filter{ AIProfile.modelOK($0) && seen.insert($0).inserted }
        guard !values.isEmpty else {throw Issue("请选择或填写模型")}
        return Array(values.prefix(800))
    }
    static func output(_ data:Data,_ format:AIProfile.Format)throws->Data {
        guard let doc=try? JSONSerialization.jsonObject(with:data) as? [String:Any],doc["error"]==nil || doc["error"] is NSNull else {throw AssistantRequest.invalid}
        typealias Map=[String:Any]
        let text:String
        switch format {
        case .chat:
            guard let choice=(doc["choices"] as? [Map])?.first,let message=choice["message"] as? Map,
                  let content=message["content"] as? String,choice["finish_reason"] as? String != "length" else {throw AssistantRequest.invalid}
            text=content
        case .messages:
            guard let parts=doc["content"] as? [Map],doc["stop_reason"] as? String != "max_tokens" else {throw AssistantRequest.invalid}
            text=parts.filter{$0["type"] as? String=="text"}.compactMap{$0["text"] as? String}.joined()
        case .responses:
            guard doc["status"] as? String=="completed", let list=doc["output"] as? [Map] else {throw AssistantRequest.invalid}
            text=list.filter{$0["type"] as? String=="message"}.flatMap{$0["content"] as? [Map] ?? []}
                .filter{$0["type"] as? String=="output_text"}.compactMap{$0["text"] as? String}.joined()
        }
        guard !text.isEmpty,text.utf8.count<=196608 else {throw AssistantRequest.invalid}
        return Data(text.utf8)
    }
    static func send(_ p:AIProfile,key:String,request:AssistantRequest)async throws->Data {
        let http=try make(p,key,request)
        return try output(await AITransport().fetch(http),p.format)
    }
}
