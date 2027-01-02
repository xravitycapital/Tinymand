import ServiceManagement
import SwiftUI
import HubCore
struct Review: View {
    @EnvironmentObject var store: Store
    let item: Tool
    let files: [Script]
    @State private var index = 0
    @State private var viewed = Set([0])
    var body: some View {
        let file = files[index]
        let approved = item.trusts(files)
        let ready = files.allSatisfy(\.executable)
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text(approved ? L("查看脚本") : L("确认文件")).font(.title2.bold())
                Text(item.title).lineLimit(1).foregroundStyle(Color.muted)
                Spacer()
                if files.count > 1 {
                    Picker("",selection:$index) { Text(L("启动")).tag(0); Text(L("停止")).tag(1) }
                        .pickerStyle(.segmented).labelsHidden().frame(width:150)
                        .onChange(of:index) { _,i in viewed.insert(i) }
                }
            }
            if !approved && item.isService {
                Text(L("请确认文件是你认识的。确认不会运行它。"))
                    .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            Text(compactPath(file.path)).font(.system(size:12,design:.monospaced)).textSelection(.enabled).foregroundStyle(Color.muted)
            if !file.risks.isEmpty {
                Label(file.risks.map { L($0) }.joined(separator:" · "),systemImage:"exclamationmark.triangle.fill").foregroundStyle(Color.ink)
            }
            if let config = item.monitorConfig {
                Text([config.label,config.httpPath.map { "GET 127.0.0.1:" + String(item.port ?? 0) + $0 }].compactMap{$0}.joined(separator:" · ")).foregroundStyle(Color.muted)
            }
            ScrollView([.vertical,.horizontal]) {
                Text(file.source).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    .fixedSize().padding(14)
            }.id(index).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                .background(Color.quiet,in:RoundedRectangle(cornerRadius:10))
            Text(L("它能做你自己能做的事。提示只看关键词，不检查它调用的其他文件。确认只对当前内容有效。"))
                .foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if !ready {
                Text(L("这个文件还没有运行权限。请先核对来源，在终端里设置权限后再来确认。")).foregroundStyle(Color.warn)
            }
            HStack {
                Button(L("访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:file.path)]) }
                Spacer()
                Button(approved ? L("完成") : L("取消")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                if !approved {
                    if viewed.count < files.count {
                        Button(L("下一步：查看关闭脚本 →")) { index = 1 }.buttonStyle(ActionStyle())
                    } else {
                        Button(L("我认识，确认")) { if store.approve(item,files) { store.sheet = nil } }
                            .buttonStyle(ActionStyle()).disabled(!ready)
                    }
                }
            }
        }.padding(24).sheetWidth(740).frame(height:580)
    }
}
struct EditTool: View {
    @EnvironmentObject var store: Store
    @State var item: Tool
    @State var port: String
    @State var service: String
    @State var health: String
    @State var page: String
    @State private var resultName = ""
    init(item: Tool) {
        _item = State(initialValue:item)
        _service = State(initialValue:item.monitorConfig?.label ?? "")
        _page = State(initialValue:item.pagePath ?? "")
        _health = State(initialValue:item.monitorConfig?.httpPath ?? "")
        _port = State(initialValue:item.port.map(String.init) ?? "")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Text(L("编辑工具")).font(.title2.bold())
            Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:11) {
                GridRow { Text(L("名称")); TextField(L("显示名称"),text:$item.title) }
                GridRow {
                    Text(L("分类"))
                    HStack {
                        TextField(L("输入自定义分类"),text:Binding(get:{L(item.category)},set:{item.category = $0}))
                        Menu(L("选择")) {
                            ForEach(Array(Set(store.categories + Suggestions.groups)).sorted(),id:\.self) { name in
                                Button(L(name)) { item.category = name }
                            }
                        }.fixedSize()
                    }
                }
                GridRow {
                    Text(L("按键短名"))
                    TextField(L("留空时使用工具名称"),text:Binding(get:{item.keyTitle ?? ""},set:{item.keyTitle = $0}))
                }
                GridRow(alignment:.top) {
                    Text(L("图标"))
                    SymbolGrid(item:$item,columns:10)
                }
                GridRow { Text(L("说明")); TextField(L("这个工具有什么用？"),text:$item.note,axis:.vertical).lineLimit(2...4) }
                if item.isWorkflow {
                    GridRow { Text(L("步骤")); Button(L("编辑步骤…")) { store.sheet = .flow(item) } }
                } else if !item.isScript {
                    GridRow { Text(L("文件位置")); choose(item.path,stop:false) }
                }
            }.textFieldStyle(.roundedBorder)
            if item.isScript {
                Rule()
                if port.isEmpty && item.stopPath == nil && service.isEmpty && health.isEmpty {
                    ResultPicker(location:$item.resultLocation,name:$resultName,reports:$item.reportsResult)
                }
                Fold(L("高级设置：运行方式、服务和本地网页")) {
                    ScrollView { advanced.padding(.trailing,8) }.frame(height:257)
                }
            }
            Rule()
            HStack {
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("保存")) {
                    item.title = item.title.trimmingCharacters(in:.whitespacesAndNewlines)
                    item.category = item.category.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !item.title.isEmpty,!item.category.isEmpty,item.path != item.stopPath,
                          port.isEmpty || (UInt16(port) ?? 0) > 0 else {
                        store.alert(L("请检查输入"),L("名称和分类不能为空，启停脚本必须不同，端口范围为 1–65535。")); return
                    }
                    item.port = UInt16(port)
                    item.pagePath = page.isEmpty ? nil : page
                    if !page.isEmpty && item.localPage == nil {
                        store.alert(L("请检查输入"),L("请填本地端口和以 / 开头的网页路径。")); return
                    }
                    item.monitorConfig = health.isEmpty && service.isEmpty ? nil :
                        Monitor(label:service.isEmpty ? nil : service,httpPath:health.isEmpty ? nil : health)
                    do {
                        try item.monitorConfig?.validate(port:item.port)
                        if item.isService { item.resultLocation = nil; item.reportsResult = nil }
                        else if let result = item.resultLocation, result.kind == .folder && !resultName.isEmpty {
                            guard let file = result.file(named:resultName) else {
                                store.alert(L("请检查输入"),L("请填写单个文件名，例如 report.pdf。")); return
                            }
                            item.resultLocation = file
                        }
                        if item.pagePath == nil { item.scriptOpensPage = nil }
                        if !item.isScript && !item.isWorkflow { _ = try item.fingerprint() }
                        if item.isScript && (try? item.files.map(Script.read)) == nil { throw Issue("Invalid script") }
                        store.edit(item)
                    } catch { store.alert(L("请检查输入"),error.localizedDescription) }
                }.buttonStyle(ActionStyle())
            }
        }.padding(26).frame(width:565)
    }
    @ViewBuilder private var advanced: some View {
        Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:11) {
            GridRow {
                Text(L("运行方式"))
                Picker("",selection:$item.mode) { ForEach(RunMode.allCases.filter { $0 != .form || item.mode == .form || store.facts[item.id]?.advice == .inputForm },id:\.self) { Text(L($0.title)).tag($0) } }
                    .labelsHidden().pickerStyle(.segmented)
            }
            GridRow { Text(L("运行脚本")); choose(item.path,stop:false) }
            GridRow { Text(L("停止脚本")); choose(item.stopPath,stop:true) }
            GridRow { Text(L("本地端口")); TextField(L("可选 · 1–65535"),text:$port) }
            GridRow { Text(L("网页路径")); TextField(L("可选，例如 / 或 /dashboard"),text:$page) }
            if !page.isEmpty {
                GridRow {
                    Text(L("启动后"))
                    Toggle(L("脚本会自行打开网页，小令无需再打开"),isOn:Binding(get:{ item.scriptOpensPage == true },set:{ item.scriptOpensPage = $0 ? true : nil }))
                }
            }
            GridRow { Text("launchd"); TextField(L("可选 · com.example.service"),text:$service) }
            GridRow { Text(L("健康检查")); TextField(L("可选 · /health"),text:$health) }
        }.textFieldStyle(.roundedBorder)
        if !page.isEmpty {
            Text(L("网页就绪后打开一次。检测到脚本自带打开命令时，小令会跳过自动打开。"))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
        }
        Text(L("需要输入或按键的脚本请使用终端。只监测当前用户的 launchd 服务和 127.0.0.1。保存配置后会定期发送本地 GET 请求，请仅填写只读健康检查路径。"))
            .font(.system(size:12)).foregroundStyle(Color.muted).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
    }
    func choose(_ path: String?, stop: Bool) -> some View {
        HStack {
            Text(path.map { URL(fileURLWithPath:$0).lastPathComponent } ?? L("未配置")).foregroundStyle(Color.muted)
                .lineLimit(1).truncationMode(.middle).help(path.map(compactPath) ?? L("可选"))
            Spacer()
            if stop && path != nil { Button(L("移除")) { item.stopPath = nil } }
            Button(L("选择…")) {
                let panel = targetPanel(item.kind)
                if panel.runModal() == .OK, let file = panel.url?.standardizedFileURL.path {
                    if stop { item.stopPath = file } else { item.path = file }
                }
            }
        }
    }
}
struct Preferences: View {
    @AppStorage("keepInDock") private var keepInDock = false
    @AppStorage(SystemSurface.spotlightKey) var spotlight = true
    @EnvironmentObject var store: Store
    @State private var login = SMAppService.mainApp.status == .enabled
    var body: some View {
        Form {
            Section {
                Toggle(L("登录时自动打开"),isOn:Binding(get:{ login },set:setLogin))
                Toggle(isOn:Binding(get:{ store.data.shortcut },set:store.setShortcut)) {
                    Text(L("用快捷键打开遥控器")); Text(L("在任何应用里按 ⌃⌥空格"))
                }
                Toggle(isOn:$spotlight) { Text(L("在聚焦搜索里找到工具")); Text(L("只登记名称和说明，不含路径")) }
                    .onChange(of:spotlight) { _,_ in store.surface.publish(store) }
                LanguagePicker()
                Button(L("设置 AI")) {store.openAISetup()}
                Toggle(L("在 Dock 保留小令"),isOn:$keepInDock)
                Button(L("修复菜单栏图标")) { store.repairIcon?() }
            }
            Section {
                ArrivalPreference()
                Toggle(isOn:$store.data.monitor) { Text(L("有新工具时提醒我")); Text(L("助手做好新的 .command 后，菜单栏图标会出现小点")) }
                    .onChange(of:store.data.monitor) { _,_ in store.save(); store.startWatching() }
                Toggle(L("包括个人主文件夹"),isOn:Binding(get:{ store.data.watchHomeFolder != false },set:{ store.data.watchHomeFolder = $0; store.save(); store.startWatching() }))
                    .disabled(!store.data.monitor)
                if store.data.monitor && store.watchedFolders.isEmpty {
                    Text(L("请添加要留意的文件夹，目前未监控任何位置。")).foregroundStyle(Color.muted)
                }
                ForEach(store.data.roots,id:\.self) { root in
                    HStack {
                        Label(compactPath(root),systemImage:"folder").lineLimit(1).truncationMode(.middle).help(compactPath(root))
                        Spacer()
                        if store.data.shellRoots?.contains(root) == true { Text("+ .sh · .zsh · .bash").font(.caption) }
                        SmallButton(icon:"minus.circle",name:L("不再查找这个文件夹")) { store.data.roots.removeAll { $0 == root }; store.data.shellRoots?.removeAll { $0 == root }; store.save(); store.startWatching() }
                    }
                }
                ForEach(store.data.pausedRoots ?? [],id:\.self) { path in
                    HStack {
                        Label(compactPath(path),systemImage:"pause.circle").lineLimit(1).truncationMode(.middle).help(path)
                        Spacer()
                        Button(L("发现 AI 工具")) { store.findProjects() }
                        SmallButton(icon:"minus.circle",name:L("不再查找这个文件夹")) {
                            store.data.pausedRoots?.removeAll { $0 == path }
                            store.data.shellRoots?.removeAll { $0 == path }
                            store.save()
                        }
                    }
                }
                HStack {
                    Button(L("添加文件夹…")) { store.addFolder() }
                    Spacer()
                    Button(L("现在查找一次")) { store.show(); store.startSweep() }.disabled(store.sweepTask != nil || store.working)
                }
                if !store.data.ignored.isEmpty {
                    Button(L("清除忽略列表（%@ 个文件）", "\(store.data.ignored.count)")) { store.data.ignored = []; store.save() }
                }
            } header: { Text(L("自动查找")) } footer: { note(L("只看本机文件，不会运行它们。")) }
            Section {
                Toggle(L("在本机对话里查找工具的来历"),isOn:Binding(get:{ store.data.readChats == true },set:{ if $0 { store.requestTracing() } else { store.forbidTracing() } }))
                LabeledContent {
                    Button(copied ? L("已复制") : L("复制助手规则")) { copyRule() }
                } label: {
                    Text(L("让助手自己写好名称和说明")); Text(L("可选。把规则发给 Codex 或 Claude"))
                }
            } header: { Text(L("和 Codex、Claude 一起用")) } footer: {
                note(L("匹配说明"))
            }
            Section {
                CompletionPreference()
                Toggle(isOn:$store.data.keepLogs) { Text(L("保存运行输出")); Text(L("只存在本机，可能包含敏感信息")) }
                    .onChange(of:store.data.keepLogs) { _,_ in store.save() }
            }
            ReleaseCheck()
        }.formStyle(.grouped).toggleStyle(.switch).scrollContentBackground(.hidden)
            .background(Color.canvas).tint(.sea).frame(width:500)
    }
    @State private var copied = false
    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color.muted).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
    }
    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { store.alert(L("暂时不能修改"),error.localizedDescription) }
        login = SMAppService.mainApp.status == .enabled
        if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
    private func copyRule() {
        let path = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/tinymand").path
        let rule = L("生成供用户使用的可执行 .command 后，调用 \"%@\" register \"脚本绝对路径\" --title \"工具名称\" --category \"分类\" --chat-title \"当前对话标题\"。Codex 可自动读取 CODEX_THREAD_ID，Claude 若有会话 UUID 则加 --claude UUID。有配套停止脚本时，用 --stop \"停止脚本绝对路径\" 一并登记；需要交互用 --mode terminal。不要自动信任或运行脚本。", "\(path)")
        let options = L("如适用，可建议 --port 8123 --page / --health /health --opens-browser yes 或 no、--workspace 名称。非服务可选 --result-file 文件、--result-folder 目录或 --reported-folder 目录。动态输出完成后将单个文件名写入 TINYMAND_RESULT_FILE。仅填已知值，交给用户审核。")
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(rule+"\n"+options,forType:.string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline:.now()+1.6) { copied = false }
    }
}
