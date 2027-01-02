import SwiftUI
import HubCore
import UniformTypeIdentifiers

extension Store {
    var spaceName:String { data.currentSpace?.name ?? L("默认空间") }
    func commitSpaces(_ next:Catalog,persist:(() -> Bool)? = nil) -> Bool {
        let old = data
        data = next
        guard persist?() ?? save() else { data = old; return false }
        return true
    }
    func switchSpace(_ id:UUID?) {
        var draft = data
        draft.selectSpace(id)
        if commitSpaces(draft) {
            navigate(.stars)
            tell(L("已切换到 %@",spaceName))
        }
    }
    func editWorkspace(_ item: Workspace?) { present(.space(item)) }
    func openKitPicker() {
        show()
        let p = NSOpenPanel()
        p.prompt = L("预览工具包")
        p.allowedContentTypes = ToolKit.extensions.compactMap { UTType(filenameExtension:$0) } + [.json]
        if p.runModal() == .OK, let url = p.url { previewKit(url) }
    }
    func previewKit(_ file:URL) {
        guard file.isFileURL else { return }
        show()
        guard sheet == nil else { tell(L("请先完成当前操作。")); return }
        guard !loadingKit else { return }
        loadingKit = true
        tell(L("正在检查工具包…"),seconds:60)
        Task {
            defer { loadingKit = false; if notice == L("正在检查工具包…") { notice = "" } }
            do {
                let kit = try await Task.detached(priority:.userInitiated) { try ToolKit.read(file) }.value
                guard sheet == nil else { tell(L("请先完成当前操作。")); return }
                sheet = .importKit(kit)
                notice = ""
            } catch { alert(L("无法打开工具包"),error.localizedDescription) }
        }
    }
}

struct SpaceMenu: View {
    @EnvironmentObject var store:Store
    var compact = false
    var didChoose: (() -> Void)? = nil
    var body:some View {
        Menu {
            Button { store.switchSpace(nil); didChoose?() } label: {
                Label(L("默认空间"),systemImage:store.data.currentSpace == nil ? "checkmark" : "house")
            }
            ForEach(store.data.spaces) { space in
                Button { store.switchSpace(space.id); didChoose?() } label: {
                    Label(space.name,systemImage:space.id == store.data.activeSpace ? "checkmark" : "square.grid.2x2")
                }
            }
            Divider()
            Button(L("新建工作空间…")) { store.editWorkspace(nil) }
            if let active = store.data.currentSpace {
                Button(L("编辑当前空间…")) { store.editWorkspace(active) }
            }
            Button(L("分享工具包…")) { store.present(.exportKit(nil)) }
            Button(L("导入工具包…")) { store.openKitPicker() }
        } label: {
            HStack(spacing:6) {
                Image(systemName:"square.grid.2x2.fill").font(.system(size:12)).foregroundStyle(Color.sea)
                Text(compact ? L("工作空间") + " · " + store.spaceName : store.spaceName)
                    .fontWeight(.semibold).lineLimit(1).truncationMode(.tail)
                if !compact { Spacer(minLength:0) }
                Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.muted)
            }.font(.system(size:12.5)).padding(.horizontal,compact ? 0 : 11)
                .frame(maxWidth:.infinity,alignment:.leading).frame(height:compact ? 26 : 33)
                .background(compact ? Color.clear : Color.ink.opacity(0.065),in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).foregroundStyle(Color.ink)
            .help(L("切换工作空间")).accessibilityLabel(L("工作空间") + " · " + store.spaceName)
    }
}

/// The same three actions are available before a user opens any menu.
struct WorkspaceActions: View {
    @EnvironmentObject var store:Store
    var compact = false
    private func action(_ icon:String,_ title:String,_ hint:String,_ perform:@escaping () -> Void) -> some View {
        Button(action:perform) {
            HStack(spacing:compact ? 5 : 9) {
                Image(systemName:icon).font(.system(size:compact ? 12 : 13,weight:.medium))
                    .frame(width:compact ? 14 : 19).foregroundStyle(Color.sea)
                Text(title).lineLimit(2).minimumScaleFactor(0.76).multilineTextAlignment(.center)
            }.font(.system(size:compact ? 12 : 13,weight:.medium))
                .frame(maxWidth:.infinity,alignment:compact ? .center : .leading)
                .padding(.horizontal,compact ? 2 : 10).frame(height:compact ? 32 : 30)
                .contentShape(Rectangle())
        }.buttonStyle(WorkspaceActionStyle(compact:compact)).help(hint)
            .accessibilityLabel(title).accessibilityHint(hint)
    }
    private var newSpace:some View {
        action("plus",compact ? L("新建空间") : L("新建工作空间"),L("给不同的事情各放一套常用按键")) { store.editWorkspace(nil) }
    }
    private var share:some View {
        action("square.and.arrow.up",L("分享工具包"),L("先选要分享的按键，再保存到本机")) { store.present(.exportKit(nil)) }
    }
    private var receive:some View {
        action("square.and.arrow.down",L("导入工具包"),L("选择收到的工具包，预览后再导入")) { store.openKitPicker() }
    }
    var body:some View {
        if compact {
            HStack(spacing:5) { newSpace; share; receive }
        } else {
            VStack(alignment:.leading,spacing:3) {
                HStack {
                    Text(L("工作空间")).font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted)
                    Spacer()
                    if let active = store.data.currentSpace {
                        Button(L("编辑")) { store.editWorkspace(active) }.font(.system(size:12)).fixedSize().accessibilityLabel(L("编辑空间"))
                            .foregroundStyle(Color.sea).buttonStyle(.plain)
                    }
                }.padding(.horizontal,10).frame(height:21)
                SpaceMenu().padding(.bottom,2)
                action("wand.and.stars",L("做别的工具"),L("生成提示词")) { store.makeTool() }
                newSpace
                share
                receive
                Rule().padding(.top,7)
            }
        }
    }
}
private struct WorkspaceActionStyle:ButtonStyle {
    let compact:Bool
    @State private var hover = false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.foregroundStyle(Color.ink)
            .background(Color.ink.opacity(configuration.isPressed ? 0.16 : hover ? 0.105 : compact ? 0.06 : 0),in:RoundedRectangle(cornerRadius:8))
            .onHover { hover = $0 }
    }
}

struct SpaceEditor: View {
    @EnvironmentObject var store:Store
    let original: Workspace?
    @State private var name:String
    @State private var ordered:[UUID]
    @State private var filter = ""
    init(original:Workspace?) {
        self.original = original
        _name = State(initialValue:original?.name ?? "")
        _ordered = State(initialValue:original?.toolIDs ?? [])
    }
    private var tools:[Tool] {
        let all = store.data.items.filter { !$0.isArchived && $0.matches(filter) }
        return all.sorted { a,b in
            let i = ordered.firstIndex(of:a.id) ?? .max, j = ordered.firstIndex(of:b.id) ?? .max
            return i == j ? a.title.localizedStandardCompare(b.title) == .orderedAscending : i < j
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(original == nil ? L("新建工作空间") : L("编辑工作空间")).font(.title2.bold())
            Text(L("一个空间就是一套按键。工具可以重复使用，切换不会停止服务。")).foregroundStyle(Color.muted)
                .fixedSize(horizontal:false,vertical:true)
            TextField(L("名称，例如 教学、写作或工作"),text:$name).textFieldStyle(.roundedBorder)
            if !name.isEmpty,let issue = store.data.workspaceNameError(name,except:original?.id) {
                Text(L(issue)).font(.callout).foregroundStyle(Color.warn)
            }
            HStack {
                Text(L("已选 %@ 个",String(ordered.count))).foregroundStyle(Color.muted)
                Spacer()
                TextField(L("搜索工具"),text:$filter).textFieldStyle(.roundedBorder).frame(width:180)
            }
            Rule()
            ScrollView {
                LazyVStack(spacing:6) {
                    if tools.isEmpty {
                        if filter.isEmpty {
                            Text(L("可以先建空白空间，稍后再放入工具。")).foregroundStyle(Color.muted).padding(20)
                        } else { EmptyToolSearch(filter:$filter) }
                    }
                    ForEach(tools) { tool in
                        HStack {
                            Toggle(isOn:Binding(get:{ ordered.contains(tool.id) },set:{ on in
                                ordered.removeAll { $0 == tool.id }
                                if on { ordered.append(tool.id) }
                            })) {
                                HStack { Glyph(item:tool,size:26)
                                    Text(tool.title).lineLimit(1); Spacer()
                                    Text(tool.isImportedCopy ? store.sourceLabel(tool) : L(tool.category))
                                        .lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).font(.caption)
                                }.contentShape(Rectangle())
                            }.toggleStyle(.checkbox)
                            if let i = ordered.firstIndex(of:tool.id) {
                                Text(String(i+1)).monospacedDigit().font(.caption).foregroundStyle(Color.muted)
                                SmallButton(icon:"chevron.up",name:L("前移")) { if i > 0 { ordered.swapAt(i,i-1) } }.disabled(i == 0)
                                SmallButton(icon:"chevron.down",name:L("后移")) { if i+1 < ordered.count { ordered.swapAt(i,i+1) } }.disabled(i+1 == ordered.count)
                            }
                        }.frame(height:32)
                    }
                }
            }.frame(height:265)
            Rule()
            HStack {
                if let space = original {
                    Button(L("删除空间…")) {
                        guard store.confirm(L("删除「%@」？",space.name),L("只删除这套按键。工具、文件和运行记录都会保留。"),L("删除空间")) else { return }
                        var draft = store.data; draft.deleteSpace(space.id)
                        if store.commitSpaces(draft) {
                            store.sheet = nil; store.navigate(.stars)
                            store.tell(L("已删除空间，工具和文件已保留。"))
                        }
                    }.buttonStyle(.plain).foregroundStyle(Color.warn)
                }
                Spacer()
                Button(L("取消")) { store.sheet = nil }.keyboardShortcut(.cancelAction).buttonStyle(ActionStyle(primary:false))
                Button(original == nil ? (ordered.isEmpty ? L("创建空白空间") : L("创建并切换")) : L("保存")) {
                    do {
                        var draft = store.data
                        var members = ordered
                        for (index,id) in (original?.toolIDs ?? []).enumerated() where draft.items.contains(where:{ $0.id == id && $0.isArchived }) {
                            members.insert(id,at:min(index,members.count))
                        }
                        try draft.updateSpace(id:original?.id,name:name,members:members)
                        if store.commitSpaces(draft) {
                            store.sheet = nil; store.navigate(.stars)
                            store.tell(original == nil ? L("已切换到 %@",store.spaceName) : L("已保存空间 · %@",store.spaceName))
                        }
                    } catch { store.alert(L("无法保存"),error.localizedDescription) }
                }.buttonStyle(ActionStyle()).disabled(store.data.workspaceNameError(name,except:original?.id) != nil)
            }
        }.padding(24).sheetWidth(550)
            .onAppear { if original == nil && name.isEmpty {name=store.suggestedSpaceName}; ordered = ordered.filter { id in store.data.items.contains(where:{ $0.id == id && !$0.isArchived }) } }
    }
}

struct EmptyToolSearch:View {
    @Binding var filter:String
    var body:some View {
        VStack(spacing:10) {
            Text(L("没有找到匹配的工具")).font(.headline)
            Text(L("搜索不会取消已选工具。")).foregroundStyle(Color.muted)
            Button(L("显示全部工具")) { filter = "" }.buttonStyle(ActionStyle(primary:false,height:30))
        }.frame(maxWidth:.infinity).padding(.vertical,20)
    }
}
