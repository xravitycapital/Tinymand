import SwiftUI
import HubCore

extension Store {
    var preferredAssistant:String {
        connections.active ?? (AssistantClient.find("Codex")==nil && AssistantClient.find("Claude") != nil ? "Claude":"Codex")
    }
    func startInterview()throws {
        let id=maker.assistant
        let client=connections.client(id)
        if client==nil {maker.configuring=true;return}
        maker.interview=try AssistantDraft(maker,client:client,language:LocaleSettings.code)
    }
    func openAISetup() {
        guard maker.requestID==nil,!maker.sending else{return}
        maker.assistant=preferredAssistant
        maker.step = .idea
        setupAssistant()
        makeTool()
    }
    func setupAssistant() {
        maker.message=""
        maker.configuring=true
    }
    func useAssistant(_ id:String)throws {
        let prior=maker.interview
        maker.assistant=id;maker.interview=nil;maker.message="";maker.configuring=false
        guard !maker.goal.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {return}
        if let prior,prior.provider==id,prior.client==connections.client(id) {maker.interview=prior}
        else {try startInterview()}
    }
}

struct AISetup:View {
    @EnvironmentObject var store:Store
    @State private var profile:AIProfile
    @State private var secret=""
    @State private var remember=true
    @State private var status=""
    @State private var models=[String]()
    @State private var job:Task<Void,Never>?
    @State private var client:AssistantClient?
    @State private var token=UUID()
    init(_ p:AIProfile) {
        _profile=State(initialValue:p)
        _client=State(initialValue:p.cli ? AssistantClient.find(p.id):nil)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Text(L("助手")).font(.headline)
                Spacer()
                Button(L("返回")){ cancel(); store.maker.configuring=false;store.maker.message="" }
            }
            Menu {
                ForEach(AIProfile.choices,id:\.id) { p in
                    if ["OpenAI","Ollama","Custom"].contains(p.id) {Divider()}
                    Button { load(p.id) } label: {
                        Label(p.display,systemImage:profile.id==p.id ? "checkmark":p.cli ? "laptopcomputer":"circle")
                    }
                }
            } label: {
                Label(profile.display,systemImage:profile.cli || profile.local ? "desktopcomputer":"network")
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.controlSize(.large).disabled(job != nil)
            if job != nil {
                HStack {ProgressView().controlSize(.small);Text(L("等待 AI 回复…"));Spacer();Button(L("取消")) {cancel()}}
            } else {
                if profile.cli {cli} else {api}
                if !status.isEmpty {Text(verbatim:status).foregroundStyle(Color.sea).fixedSize(horizontal:false,vertical:true)}
                if !profile.cli || client != nil {
                    Button {
                        do {
                            try store.connections.save(profile,input:secret,remember:remember)
                            secret=""
                            try store.useAssistant(profile.id)
                        } catch {failure(error)}
                    } label: {Text(L("保存并继续")).frame(maxWidth:.infinity)}.buttonStyle(ActionStyle(height:36))
                }
                HStack {
                    Button(L("生成提示词")) {
                        store.maker.configuring=false;store.maker.interview=nil
                        store.maker.message=""
                        if !store.maker.goal.isEmpty {store.maker.prompt=(try? store.maker.generate()) ?? ""}
                    }.buttonStyle(.plain).foregroundStyle(Color.link)
                    Spacer()
                    if !profile.cli && (store.connections.active==profile.id || store.connections.hasKey(store.connections.entry(profile.id))) {
                        Button(L("移除连接"),role:.destructive) {
                            if store.confirm(L("移除连接"),profile.display,L("移除连接")) {
                                do {try store.connections.forget(profile.id);load(profile.id);store.maker.interview=nil}
                                catch {failure(error)}
                            }
                        }
                    }
                }
            }
        }.onDisappear{cancel();secret=""}
    }
    private func hint(_ text:String)->some View {
        Text(L(text)).font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder var cli:some View {
        if let client {
            Label(L("已找到，登录后即可使用"),systemImage:"checkmark.circle").foregroundStyle(Color.sea)
            DisclosureGroup(L("文件位置")) {Text(verbatim:client.executable.path).font(.caption).foregroundStyle(Color.muted).textSelection(.enabled)}
            hint("登录会打开助手的官方页面。已登录可直接继续。")
            HStack {
                Button(L("登录")) {authorize(client,.login)}
                Button(L("检查登录")) {authorize(client,.status)}
                if let guide=profile.guide {Link(L("官方指南"),destination:guide)}
            }
        } else {
            hint("还没装好？按官方指南安装命令行工具，再回来检查。")
            if let guide=profile.guide {Link(L("官方指南")+" · "+profile.display,destination:guide)}
            HStack {
                Button(L("重新检查")) {load(profile.id);if client==nil {status=L("没找到可用的命令行工具。可以改用复制方式。")}}
                if let other=AssistantClient.find(profile.id=="Claude" ? "Codex":"Claude") {
                    Button(other.displayName){load(other.provider)}
                }
            }
            hint("也可以选择在线 API 或本机模型。")
        }
    }
    @ViewBuilder var api:some View {
        if profile.local {
            hint("先在本机启动模型服务，再读取模型。")
        } else {
            hint("从服务商获取 API 密钥。订阅和 API 可能分开计费。")
        }
        if let guide=profile.guide { Link(L(profile.local || profile.id=="Qwen" ? "官方指南":"获取 API 密钥")+" · "+profile.display,destination:guide) }
        if profile.editable {
            if profile.id=="Custom" {
                Picker("API",selection:$profile.format) {ForEach(AIProfile.Format.allCases,id:\.self) {Text(verbatim:$0.rawValue).tag($0)}}
                    .onChange(of:profile.format) { _,_ in invalidate() }
            }
            TextField("Base URL",text:$profile.base,prompt:Text("https://…/v1")).textFieldStyle(.roundedBorder)
                .onChange(of:profile.base) {_,_ in invalidate()}
        } else {Text(verbatim:profile.base).font(.caption).foregroundStyle(Color.muted).textSelection(.enabled)}
        let stored=(try? profile.checked(list:true)).map(store.connections.hasKey) ?? false
        HStack {
            SecureField(stored ? "API Key · "+L("已保存") : "API Key"+(profile.needsKey ? "":" · "+L("可选")),text:$secret)
                .textFieldStyle(.roundedBorder).accessibilityLabel("API Key")
            Toggle(L("在本机记住密钥"),isOn:$remember)
        }
        HStack {
            TextField(L("模型"),text:$profile.model).textFieldStyle(.roundedBorder)
            if !models.isEmpty {
                Menu(L("模型")) {ForEach(models,id:\.self) { name in Button(name){profile.model=name} }}
                    .fixedSize()
            }
            Button(L("读取模型")) {list()}
        }
        hint("只向此地址查询模型，不发送需求。")
    }
    private func invalidate() {models=[];secret="";status=""}
    private func load(_ id:String) {
        invalidate();remember=true;profile=store.connections.entry(id)
        client=profile.cli ? AssistantClient.find(id):nil
    }
    private func cancel(){token=UUID();job?.cancel();job=nil}
    private func failure(_ error:Error) {status=L((error as? Issue)?.errorDescription ?? "保存失败")}
    private func authorize(_ cli:AssistantClient,_ mode:AssistantClient.Access) {
        guard job==nil else{return}
        let label=L(mode == .login ? "登录":"检查登录")
        guard store.confirm(label+" · "+cli.displayName,L("登录会打开助手的官方页面。已登录可直接继续。"),label) else{return}
        run {
            try await cli.authorize(mode)
            try Task.checkCancellation()
            status=L("已登录")
        }
    }
    private func list() {
        guard job==nil else{return}
        do {
            let p=try profile.checked(list:true)
            guard store.confirm(L("读取模型"),p.base+"/models\n"+L("只向此地址查询模型，不发送需求。"),L("读取模型")) else{return}
            let request=try AITransport.make(p,store.connections.key(p,input:secret),nil)
            run {
                let found=try AITransport.models(await AITransport().fetch(request))
                try Task.checkCancellation()
                models=found
                if !found.contains(profile.model) {profile.model=found[0]}
                status=L("模型")+" · "+String(found.count)
            }
        }catch {failure(error)}
    }
    private func run(_ operation:@escaping @MainActor ()async throws->Void) {
        status="";token=UUID();let id=token
        job=Task { @MainActor in
            defer {if token==id{job=nil}}
            do {try await operation()}catch {if token==id {failure(error)}}
        }
    }
}
