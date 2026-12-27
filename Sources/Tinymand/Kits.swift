import SwiftUI
import HubCore
import UniformTypeIdentifiers

private extension ToolKit {
    var sharingSummary:String {
        let files = requiredFileCount
        if scripts.isEmpty { return L("仅分享按键 · 对方需选 %@ 个文件",String(files)) }
        if files == 0 { return L("内含 %@ 份脚本 · 无需另选文件",String(scripts.count)) }
        return L("内含 %@ 份脚本 · 对方还需选 %@ 个文件",String(scripts.count),String(files))
    }
}

struct ExportKit:View {
    @EnvironmentObject var store:Store
    let single:UUID?
    @State private var name = ""
    @State private var about = ""
    @State private var order:[UUID] = []
    @State private var include = Set<UUID>()
    @State private var filter = ""
    @State private var preview:ToolKit?
    @State private var initialized = false
    @State private var reviewTool:Tool?
    @State private var reviewScripts:[Script] = []
    @State private var justReviewed:UUID?
    private var nameIssue:String? {
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if clean.isEmpty { return L("请填写工具包名称。") }
        if clean.count > 30 || clean.contains("/") || clean.contains("\\") || clean.contains(where:{$0.isNewline}) {
            return L("工具包名称最多 30 个字，不能有斜杠或换行。")
        }
        return nil
    }
    private func checkScript(_ tool:Tool) {
        guard let live = store.currentRecord(tool.id),!live.isArchived,!store.busy(live) else {return}
        do {
            reviewScripts = try live.files.map(Script.read)
            reviewTool = live
        } catch { store.alert(L("读取脚本失败"),error.localizedDescription) }
    }
    private var dependencies:Set<UUID> {
        Set(store.data.items.filter { order.contains($0.id) }.flatMap { $0.action?.steps ?? [] })
    }
    private var rows:[Tool] {
        let needed = dependencies
        return store.data.items.filter { !$0.isArchived && $0.matches(filter) }.sorted {
            let x = order.firstIndex(of:$0.id) ?? (needed.contains($0.id) ? 1000 : 1001)
            let y = order.firstIndex(of:$1.id) ?? (needed.contains($1.id) ? 1000 : 1001)
            return x == y ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : x < y
        }
    }
    var body:some View {
        if let tool = reviewTool {
            FirstUse(item:tool,files:reviewScripts,returnToFlow:{
                if let current = store.currentRecord(tool.id), !store.pending(current) { justReviewed = tool.id }
                reviewTool = nil
                reviewScripts = []
            },forSharing:true)
        } else { editor }
    }
    private var editor:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text(preview == nil ? L("分享工具包") : L("确认分享内容")).font(.title2.bold())
                Spacer()
                Text(L("已选 %@ 个",String(order.count))).foregroundStyle(Color.muted)
            }
            if let package = preview {
                Text(package.name).font(.headline)
                Label(package.sharingSummary,systemImage:"shippingbox").font(.callout.weight(.medium)).foregroundStyle(Color.sea)
                    .fixedSize(horizontal:false,vertical:true)
                if !package.about.isEmpty { Text(package.about).lineLimit(4) }
                Text(L("只保存在本机。自动检查可能漏掉隐私，请逐项查看名称、说明和脚本。")).foregroundStyle(Color.muted)
                KitNotes(kit:package)
                ScrollView {
                    VStack(alignment:.leading,spacing:10) {
                        ForEach(package.layout.keys) { key in
                            KitRow(kit:package,key:key)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            } else {
                Text(single == nil ? L("勾选要分享的工具，或点“当前空间”选中整套按键。") : L("默认只选这个工具。要分享整套按键，点“当前空间”。"))
                    .foregroundStyle(Color.muted).font(.callout)
                TextField(L("工具包名称"),text:$name).textFieldStyle(.roundedBorder)
                if let issue = nameIssue { Text(issue).font(.callout).foregroundStyle(Color.warn) }
                TextField(L("写给接收人的说明、所需应用或依赖（可选）"),text:$about,axis:.vertical)
                    .lineLimit(2...4).textFieldStyle(.roundedBorder)
                Text(L("默认只分享按键。要让对方拿到脚本，请先确认文件，再勾选“附带源码”。项目文件和依赖不会一起打包。"))
                    .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button(L("当前空间")) { order = store.data.pinned.map(\.id); include = []; filter = "" }
                    Button(L("清空选择")) { order = []; include = [] }
                    Spacer()
                    TextField(L("搜索工具"),text:$filter).textFieldStyle(.roundedBorder).frame(width:172)
                }
                ScrollView {
                    LazyVStack(spacing:6) {
                        if rows.isEmpty {
                            if !filter.isEmpty { EmptyToolSearch(filter:$filter) }
                            else {
                                VStack(spacing:10) {
                                    Text(L("暂时没有可分享的工具")).font(.headline)
                                    Text(L("先把脚本、应用或文件添加到小令，再勾选要分享的按键。"))
                                        .foregroundStyle(Color.muted).multilineTextAlignment(.center)
                                    Button(L("添加工具…")) { store.pickFiles() }
                                        .buttonStyle(ActionStyle(primary:false,height:30))
                                }.padding(.vertical,20)
                            }
                        }
                        ForEach(rows) { tool in
                            HStack {
                                Toggle(tool.title,isOn:Binding(get:{ order.contains(tool.id) },set:{ yes in
                                    order.removeAll { $0 == tool.id }
                                    if yes { order.append(tool.id) }
                                    include.formIntersection(Set(order).union(dependencies))
                                })).lineLimit(1)
                                if tool.isImportedCopy {
                                    Text(store.sourceLabel(tool)).font(.caption).foregroundStyle(Color.muted)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                if dependencies.contains(tool.id) && !order.contains(tool.id) { Text(L("关联步骤")).font(.caption).foregroundStyle(Color.muted) }
                                if (order.contains(tool.id) || dependencies.contains(tool.id)) && tool.isScript {
                                    if store.pending(tool) {
                                        Text(L("仅按键")).font(.caption).foregroundStyle(Color.muted)
                                        Button(L("确认脚本…")) { checkScript(tool) }
                                            .disabled(store.busy(tool)).help(L("核对后可选择是否附带源码，不会运行脚本。"))
                                            .accessibilityLabel(L("确认脚本…") + " · " + tool.title + (tool.isImportedCopy ? " · " + store.sourceLabel(tool) : ""))
                                    } else {
                                        if justReviewed == tool.id && !include.contains(tool.id) {
                                            Text(L("已确认，需另勾选")).font(.caption).foregroundStyle(Color.sea)
                                        }
                                        Toggle(L("附带源码"),isOn:Binding(get:{include.contains(tool.id)},set:{ yes in
                                            if !yes { include.remove(tool.id); return }
                                            do { _ = try ToolKit.payload(tool); include.insert(tool.id) }
                                            catch { store.alert(L("无法附带脚本"),error.localizedDescription) }
                                        })).accessibilityLabel(L("附带源码") + " · " + tool.title + (tool.isImportedCopy ? " · " + store.sourceLabel(tool) : ""))
                                    }
                                }
                            }.toggleStyle(.checkbox).frame(height:30)
                        }
                    }
                }
            }
            Rule()
            HStack {
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                if preview == nil && order.isEmpty { Text(L("请先勾选工具")).foregroundStyle(Color.muted) }
                Spacer()
                if let package = preview {
                    Button(L("上一步")) { preview = nil; filter = "" }.buttonStyle(ActionStyle(primary:false))
                    Button(L("保存工具包…")) { write(package) }.buttonStyle(ActionStyle())
                } else {
                    Button(L("预览工具包")) {
                        do { preview = try ToolKit(catalog:store.data,selection:order,name:name,about:about,include:include) }
                        catch { store.alert(L("无法生成工具包"),error.localizedDescription) }
                    }.buttonStyle(ActionStyle()).disabled(order.isEmpty || nameIssue != nil)
                }
            }
        }.padding(24).frame(width:600,height:550)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if let single { order = [single]; name = String((store.data.items.first { $0.id == single }?.title ?? "").prefix(30)) }
            else { order = store.data.pinned.map(\.id); name = store.data.currentSpace?.name ?? L("我的工具包") }
        }
    }
    private func write(_ package:ToolKit) {
        let p = NSSavePanel(); p.nameFieldStringValue = package.name + "." + ToolKit.fileExtension
        p.allowedContentTypes = [UTType(filenameExtension:ToolKit.fileExtension) ?? .data]
        guard p.runModal() == .OK,let url = p.url else { return }
        do {
            // Revalidate selected content after the save dialog, without silently changing the preview.
            let fresh = try ToolKit(catalog:store.data,selection:order,name:name,about:about,include:include)
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            guard try encoder.encode(fresh) == encoder.encode(package) else { throw Issue("工具已变更，请重新选择。") }
            try package.write(to:url)
            store.sheet = nil; store.tell(L("已保存 · %@",package.sharingSummary),seconds:8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { store.alert(L("导出失败"),error.localizedDescription) }
    }
}

struct KitRow:View {
    let kit:ToolKit
    let key:HubCore.Layout.Key
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Text(key.title).fontWeight(.medium)
                Spacer()
                Text(key.kind.caption + " · " + L(key.category)).font(.caption).foregroundStyle(Color.muted)
            }
            if let caption = key.caption, !caption.isEmpty { Text(L("按键短名 · %@",caption)).font(.caption) }
            if key.kind == .workflow {
                Text(key.steps.compactMap { id in kit.layout.keys.first(where:{ $0.id == id })?.title }.joined(separator:" → ")).font(.callout)
            } else if kit.scripts[key.id+".target"] != nil {
                ForEach([key.target,key.stop].compactMap{$0},id:\.self) { token in
                    if let file = kit.scripts[token] {
                        DisclosureGroup(token == key.stop ? L("查看关闭脚本") : L("查看附带脚本")) {
                            Text(file.text).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                                .frame(maxWidth:.infinity,alignment:.leading).padding(8)
                        }
                    }
                }
            } else { Text(L("需要接收方选择本机文件")).font(.caption).foregroundStyle(Color.muted) }
        }.padding(11).background(Color.quiet,in:RoundedRectangle(cornerRadius:9))
    }
}
struct KitNotes:View {
    let kit:ToolKit
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            if kit.layout.keys.contains(where:{$0.kind == .script}) {
                Text(L("端口和状态监测需在接收端重新设置。")).foregroundStyle(Color.muted)
            }
            if kit.mayNeedProject {
                Text(L("有脚本可能依赖同目录的其他文件。工具包不含这些文件，运行前请核对。")).foregroundStyle(Color.warn)
            }
        }.font(.callout).fixedSize(horizontal:false,vertical:true)
    }
}

struct ImportKit: View {
    @EnvironmentObject var store:Store
    let kit: ToolKit
    @State private var name = ""
    @State private var bindings:[String:String] = [:]
    @State private var install:Bool?
    @State private var reuse:ToolKit.Reuse?
    @State private var another = false
    private struct Check:Equatable {
        let useScripts:Bool?
        let bindings:[String:String]
        let items:[Tool]
        let spaces:[Workspace]
    }
    private var check:Check { Check(useScripts:install,bindings:bindings,items:store.data.items,spaces:store.data.spaces) }
    @State private var checked:Check?
    private var checking:Bool { checked != check || reuse == nil }
    private var matchingSpace:Workspace? { checking ? nil : reuse?.workspace }
    private var openingExisting:Bool { matchingSpace != nil && !another }
    private var folder:URL { store.library.folder.appendingPathComponent("Toolkits") }
    private var includeScripts:Bool { install ?? (reuse?.workspace != nil) }
    private var primaryLabel:String {
        if openingExisting { return L("打开已有空间") }
        if another && matchingSpace != nil { return L("新建并复用工具") }
        if let reuse, reuse.count == kit.layout.keys.count { return L("用已有工具创建") }
        return L("导入并切换")
    }
    @State private var reasons:[String:ModeReason] = [:]
    @State private var conflicts:[String:ToolKit.Conflict] = [:]
    @State private var conversions:Set<UUID> = []
    @State private var uncertain:Set<String> = []
    @State private var dependencies:[String] = []
    @State private var missing:[String] = []
    private var choosing:Bool { install == nil && !kit.scripts.isEmpty && matchingSpace == nil }
    private var unresolved:Bool {
        conflicts.values.contains { value in
            if case .requiresBackground(let t) = value { return store.active(t) || !conversions.contains(t.id) }
            if case .uncertain(_,let id,let signature) = value {
                return !uncertain.contains(signature) || store.data.items.contains { $0.id == id && store.active($0) }
            }
            return true
        }
    }
    private func resolve() async {
        let request = check
        let snapshot = store.data, library = folder, payload = kit
        let matched = await Task.detached(priority:.userInitiated) {
            payload.reuse(in:snapshot,root:library,bindings:request.bindings,useScripts:request.useScripts != false)
        }.value
        guard !Task.isCancelled, request == check else { return }
        reuse = matched
        checked = request
        if matched.workspace == nil { another = false }
        var issues = [String:ToolKit.Conflict]()
        for key in kit.layout.keys {
            if matched.ids[key.id] != nil && key.target.flatMap({ matched.files[$0] }) != nil { continue }
            issues[key.id] = kit.bindingConflict(for:key,in:store.data,bindings:bindings,useScripts:includeScripts)
        }
        reasons = [:]
        for key in kit.layout.keys {
            if case .invalidStep = issues[key.id],let token = key.target,let path = bindings[token],
               !(install == true && kit.scripts[token] != nil) {
                let assessment = ModeAssessment.inspect([path])
                if assessment.kind != .canRunQuietly { reasons[token] = assessment.reason }
            }
        }
        conflicts = issues
        uncertain.formIntersection(issues.values.compactMap {
            if case .uncertain(_,_,let signature) = $0 { return signature }
            return nil
        })
        conversions.formIntersection(issues.values.compactMap {
            if case .requiresBackground(let t) = $0 { return t.id }
            if case .uncertain(_,let id,_) = $0 { return id }
            return nil
        })
    }
    private var required:[String] {
        kit.layout.keys.flatMap { key in
            [key.target,key.stop].compactMap{$0}.filter { install == false || kit.scripts[$0] == nil }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("导入工具包")).font(.title2.bold())
                Spacer()
                Text(L("%@ 个工具",String(kit.layout.keys.count))).foregroundStyle(Color.muted)
            }
            if let match = matchingSpace {
                VStack(alignment:.leading,spacing:6) {
                    Label(L("已有相同工具的空间「%@」",match.name),systemImage:"checkmark.circle.fill").font(.headline).foregroundStyle(Color.sea)
                    Text(L("直接打开即可。不会复制脚本，也不会改变原来的顺序和确认状态。"))
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                    Toggle(L("另建一个空间，沿用这些工具"),isOn:$another).toggleStyle(.checkbox)
                }.padding(11).frame(maxWidth:.infinity,alignment:.leading).background(Color.quiet,in:RoundedRectangle(cornerRadius:10))
            } else if let reuse, reuse.count > 0 && !checking {
                Label(L("找到 %@ 个相同工具，将沿用已有文件和设置。",String(reuse.count)),systemImage:"link")
                    .font(.callout).foregroundStyle(Color.sea)
            }
            if !openingExisting {
                TextField(L("新工作空间名称"),text:$name).textFieldStyle(.roundedBorder)
                if let issue = store.data.workspaceNameError(name) {
                    Text(L(issue)).foregroundStyle(Color.warn).font(.callout)
                }
            }
            if !kit.about.isEmpty {
                ScrollView { Text(kit.about).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                    .frame(height:kit.about.count > 80 ? 64 : 37)
            }
            if !kit.scripts.isEmpty && matchingSpace == nil {
                HStack(spacing:12) {
                    Text(L("脚本来源")).fontWeight(.medium)
                    sourceChoice(true,L("使用包内脚本"))
                    sourceChoice(false,L("自己选文件"))
                }
                Text(L("只导入可信来源。相同脚本会沿用本机副本，其余另存。导入不会运行脚本。"))
                    .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                if install == true && !dependencies.isEmpty {
                    let hint = L("可能需要") + " " + dependencies.joined(separator:", ")
                    let extra = missing.isEmpty ? "" : " · " + L("未找到") + " " + missing.joined(separator:", ")
                    Text(hint + extra)
                        .foregroundStyle(missing.isEmpty ? Color.muted : .warn).font(.callout)
                }
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    KitNotes(kit:kit)
                    ForEach(kit.layout.keys) { key in
                        KitRow(kit:kit,key:key)
                        if let path = key.target, required.contains(path) { choose(path,kind:key.kind) }
                        if let path = key.stop, required.contains(path) { choose(path,kind:.script) }
                        if let conflict = conflicts[key.id] {
                            explanation(conflict,key:key).font(.callout).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                }
            }
            Rule()
            Text(L("同一个本机工具会沿用已有设置。导入不会覆盖原文件。")).font(.caption).foregroundStyle(Color.muted)
            HStack {
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Spacer()
                let remaining = required.filter { bindings[$0] == nil }.count
                if checking { Text(L("正在检查已有工具…")).foregroundStyle(Color.muted) }
                else if choosing { Text(L("请先选择脚本来源")).foregroundStyle(Color.muted) }
                else if unresolved { Text(L("请处理上面的提示")).foregroundStyle(Color.warn) }
                else if remaining > 0 { Text(L("还需选择 %@ 个文件",String(remaining))).foregroundStyle(Color.muted) }
                Button(primaryLabel) {
                    guard !checking, let reuse else { return }
                    do {
                        let next = try kit.installing(into:store.data,in:store.library.folder.appendingPathComponent("Toolkits"),bindings:bindings,
                            spaceName:name,useScripts:includeScripts,
                            approvedConversions:conversions.filter { id in
                                store.data.items.contains { $0.id == id && !store.active($0) }
                            },approvedUncertain:uncertain,expectedReuse:reuse,anotherSpace:another) { draft in
                                guard store.commitSpaces(draft) else { throw Issue("无法保存") }
                            }
                        store.sheet = nil; store.navigate(.stars); store.refreshFacts()
                        store.tell(L("已切换到 %@",next.currentSpace?.name ?? name))
                    } catch { store.alert(L("导入失败"),error.localizedDescription) }
                }.buttonStyle(ActionStyle()).disabled(checking || choosing || unresolved || remaining > 0 || (!openingExisting && store.data.workspaceNameError(name) != nil))
            }
        }.padding(24).frame(width:600,height:586)
        .onChange(of:install) { conversions.removeAll(); uncertain.removeAll(); another = false }
        .task(id:check) { await resolve() }
        .onAppear {
            dependencies = kit.requiredTools
            missing = dependencies.filter(ToolKit.needsInstall)
            var n = kit.name
            var index = 2
            while store.data.spaces.contains(where:{ $0.name.localizedCaseInsensitiveCompare(n) == .orderedSame }) || ["默认","默认空间","default"].contains(n.lowercased()) {
                n = String(kit.name.prefix(24)) + " " + String(index); index += 1
            }
            name = n
        }
    }
    private func sourceChoice(_ choice:Bool,_ title:String) -> some View {
        Button { install = choice } label: {
            Label(title,systemImage:install == choice ? "checkmark.circle.fill" : "circle")
                .padding(.horizontal,10).frame(height:32)
                .background(install == choice ? Color.accentColor.opacity(0.2) : Color.quiet,in:RoundedRectangle(cornerRadius:7))
        }.buttonStyle(.plain).accessibilityAddTraits(install == choice ? .isSelected : [])
    }
    @ViewBuilder private func explanation(_ conflict:ToolKit.Conflict,key:HubCore.Layout.Key) -> some View {
        switch conflict {
        case .requiresBackground(let t):
            if store.active(t) {
                Text(L("「%@」正在使用，请先停止或改选文件。",t.title)).foregroundStyle(Color.warn)
            } else {
                VStack(alignment:.leading,spacing:4) {
                    Text(L("工作流只能使用后台脚本。也可以改选文件。")).foregroundStyle(Color.warn)
                    Toggle(L("将本机「%@」改成后台运行，使用前重新确认",t.title),isOn:Binding(
                        get:{ conversions.contains(t.id) },
                        set:{ if $0 { conversions.insert(t.id) } else { conversions.remove(t.id) } }
                    )).toggleStyle(.checkbox)
                }
            }
        case .uncertain(let title,let id,let signature):
            if store.data.items.contains(where:{ $0.id == id && store.active($0) }) {
                Text(L("「%@」正在使用，请先停止或改选文件。",title)).foregroundStyle(Color.warn)
            } else {
                VStack(alignment:.leading,spacing:4) {
                    Text(L("无法判断是否需要终端。如需输入，后台运行可能失败。")).foregroundStyle(Color.warn)
                    Toggle(id == nil ? L("同意「%@」在后台运行，使用前先确认",title) : L("将本机「%@」改成后台运行，使用前重新确认",title),
                           isOn:Binding(get:{ uncertain.contains(signature) },set:{ checked in
                        if checked {
                            uncertain.insert(signature)
                            if let id { conversions.insert(id) }
                        } else {
                            uncertain.remove(signature)
                            if let id { conversions.remove(id) }
                        }
                    })).toggleStyle(.checkbox)
                }
            }
        case .archived(let name):
            Text(L("「%@」已收起，请先恢复它或改选文件。",name)).foregroundStyle(Color.warn)
        case .different(let name):
            Text(L("该文件与「%@」的配置冲突，请选择其他文件。",name)).foregroundStyle(Color.warn)
        case .invalidStep(let name):
            VStack(alignment:.leading,spacing:4) {
                Text(L("「%@」不能用在工作流中，请选择可独立在后台运行的脚本。",name)).foregroundStyle(Color.warn)
                if let token = key.target, !(install == true && kit.scripts[token] != nil), let path = bindings[token],
                   let reason = reasons[token] {
                    Text(L(reason.explanation)).foregroundStyle(Color.muted).help(compactPath(path))
                }
            }
        case .repeated(let name):
            Text(L("文件已用于「%@」，请改选其他文件。",name)).foregroundStyle(Color.warn)
        }
    }
    func choose(_ token:String,kind:ActionKind) -> some View {
        HStack {
            Text(token.hasSuffix(".stop") ? L("停止脚本") : L("本机文件"))
            Text(bindings[token].map(compactPath) ?? L("未绑定")).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted)
            Spacer()
            Button(L("选择…")) {
                let p = targetPanel(kind)
                if p.runModal() == .OK { bindings[token] = p.url?.standardizedFileURL.path }
            }
        }.padding(.horizontal,10)
    }
}
