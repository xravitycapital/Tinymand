import SwiftUI
import HubCore

struct Home: View {
    @EnvironmentObject var store: Store
    @State var drop = false
    var body: some View {
        GeometryReader { space in HStack(spacing:0) {
            Sidebar().frame(width:196)
            Rectangle().fill(Color.rule).frame(width:1)
            LibraryView()
            if store.selection.editing {
                Rectangle().fill(Color.rule).frame(width:1)
                BatchDetail().frame(width:min(365,max(313,space.size.width*0.3)))
            } else if let item = store.current {
                Rectangle().fill(Color.rule).frame(width:1)
                Detail(item:item).id(item.id).frame(width:min(365,max(313,space.size.width*0.3)))
            }
        } }
        // The columns reach the top of the window. Their controls start below the title bar, so it can still be dragged.
        .ignoresSafeArea(edges:.top)
        .background(Color.canvas).foregroundStyle(Color.ink).tint(.sea)
        .overlay { if drop { RoundedRectangle(cornerRadius:16).stroke(Color.sea,lineWidth:4).allowsHitTesting(false) } }
        .dropDestination(for:URL.self) { urls,_ in
            guard urls.allSatisfy(\.isFileURL) else { return false }
            store.addFiles(urls); return true
        } isTargeted: { drop = $0 }
        .panels(store)
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store
    @AppStorage("sidebarMore") private var more = false
    private static let upkeep: [SectionID] = [.pending,.modes,.cleanup,.shelf]
    private var expanded: Bool { more || Self.upkeep.contains(store.scope) }
    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).padding(.leading,12).padding(.top,18).padding(.bottom,5)
    }
    private func foot(_ icon: String,_ text: String,_ act: @escaping () -> Void) -> some View {
        Button(action:act) {
            HStack(spacing:10) { Image(systemName:icon).frame(width:20).foregroundStyle(Color.muted); Text(text).lineLimit(2).minimumScaleFactor(0.85); Spacer(minLength:0) }.frame(minHeight:30).contentShape(Rectangle())
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            Wordmark(size:14).padding(.leading,23).padding(.top,40).padding(.bottom,14)
            WorkspaceActions().padding(.horizontal,12).padding(.bottom,9)
            ScrollView {
                VStack(alignment:.leading,spacing:3) {
                    ForEach([SectionID.all,.stars,.running,.recent],id:\.self) { NavRow(scope:$0) }
                    if store.count(.cleanup)>0 {NavRow(scope:.cleanup)}
                    if !store.categories.isEmpty {
                        heading(L("分类"))
                        ForEach(store.categories,id:\.self) { NavRow(scope:.group($0)) }
                    }
                    Button { withAnimation(.easeOut(duration:0.15)) { more.toggle() } } label: {
                        HStack(spacing:6) {
                            Text(L("整理")).font(.system(size:12,weight:.medium))
                            Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold)).rotationEffect(.degrees(expanded ? 90 : 0))
                            Spacer()
                        }.foregroundStyle(Color.muted).padding(.leading,12).padding(.top,18).padding(.bottom,5).contentShape(Rectangle())
                    }.accessibilityValue(expanded ? L("已展开") : L("已收拢"))
                    if expanded { ForEach(Self.upkeep.filter{$0 != .cleanup || store.count(.cleanup)==0},id:\.self) { NavRow(scope:$0) } }
                }.padding(.horizontal,12)
            }.scrollIndicators(.hidden)
            VStack(spacing:0) {
                // Nothing is checked on a clock, so the last time is worth showing.
                foot("sparkles",L("发现 AI 工具")) { store.findProjects() }.disabled(store.sweepTask != nil || store.working)
                foot("arrow.clockwise",L("刷新运行状态")) { store.refreshStatus() }.disabled(store.manualRefresh)
                    .help(store.checkedAt.map { L("上次检查：%@",$0.formatted(.dateTime.hour().minute())) } ?? L("刷新运行状态"))
                foot("clock.arrow.circlepath",L("运行历史")) { store.sheet = .history }
                foot("externaldrive",L("备份与修复")) { store.sheet = .maintenance }
                foot("gearshape",L("设置")) { store.openSettings?() }
            }.padding(.leading,24).padding(.top,8).padding(.bottom,14)
        }.buttonStyle(.plain).font(.system(size:13)).background(Color.quiet.ignoresSafeArea())
    }
}
struct NavRow: View {
    @EnvironmentObject var store: Store
    var scope: SectionID
    @State private var hover = false
    var body: some View {
        let count = store.count(scope)
        let selected = store.scope == scope
        Button { store.navigate(scope) } label: {
            HStack(spacing:10) {
                Image(systemName:scope.icon).frame(width:20).foregroundStyle(selected ? Color.ink : .muted)
                Text(scope.name).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:2)
                Text(count > 0 && scope.counts ? "\(count)" : "").font(.system(size:12,weight:.medium,design:.rounded))
                    .foregroundStyle(Color.muted)
            }.font(.system(size:13,weight:selected ? .medium : .regular))
                .foregroundStyle(Color.ink)
                .padding(.horizontal,12).frame(height:32)
                .background(Color.white.opacity(selected ? 0.09 : hover ? 0.04 : 0),in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.onHover { hover = $0 }.help(scope.name)
    }
}
struct LibraryView: View {
    @EnvironmentObject var store: Store
    @FocusState var search: Bool
    @FocusState private var listFocus:Bool
    @State private var hovering = false
    private var emptyList:some View {
        let emptyPad = store.scope == .stars && store.query.isEmpty && store.kind == .all && store.data.pinned.isEmpty
        return VStack(spacing:14) {
            Image(systemName:emptyPad ? "square.grid.2x2" : store.data.items.isEmpty ? "square.stack.3d.up" : "magnifyingglass")
                .font(.system(size:36,weight:.light)).foregroundStyle(Color.muted)
            if store.data.needsWelcome == true { Onboarding() }
            else if !store.query.isEmpty || store.kind != .all || store.modeFilter != nil || store.selection.unused {
                Text(L("没有找到匹配的工具")).font(.title3.weight(.semibold))
                Button(L("清除筛选")) {
                    store.query="";store.kind = .all;store.modeFilter=nil;store.selection.unused=false;search=true
                }.buttonStyle(ActionStyle())
            } else if emptyPad {
                Text(L("这个空间还没有按键")).font(.title3.weight(.semibold))
                if let current = store.data.currentSpace, store.data.items.contains(where:{ !$0.isArchived }) {
                    Text(L("选择已有工具，或添加新的文件和应用。")).foregroundStyle(Color.muted)
                    Button(L("选择工具")) { store.editWorkspace(current) }.buttonStyle(ActionStyle())
                } else {
                    Text(L("添加工具后，按键就会出现在这里。")).foregroundStyle(Color.muted)
                }
                Button(L("添加工具…")) { store.pickFiles(toPad:true) }.buttonStyle(ActionStyle(primary:false))
            } else if store.data.items.isEmpty {
                Text(L("放进你的第一个工具")).font(.title3.weight(.semibold))
                Text(L("自动查找，或把文件、应用直接拖进来")).foregroundStyle(Color.muted)
                HStack {
                    Button(L("自动查找工具")) { store.startSweep() }.buttonStyle(ActionStyle()).disabled(store.sweepTask != nil)
                    Button(L("自己选择…")) { store.pickFiles() }.buttonStyle(ActionStyle(primary:false))
                }
                Button(L("导入工具包")) { store.openKitPicker() }.buttonStyle(.plain).foregroundStyle(Color.sea)
            } else {
                Text(store.scope == .modes ? L("这个分类暂时没有工具") : store.scope == .cleanup ? L("目前没有需要整理的工具") : L("这里还没有工具"))
                    .font(.title3.weight(.semibold))
                Text(L("试试其他关键词、分类或筛选条件")).foregroundStyle(Color.muted)
                Button(L("查看全部")) { store.navigate(.all) }.buttonStyle(ActionStyle())
            }
        }.multilineTextAlignment(.center).padding(.horizontal,18).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var body: some View {
        let items = store.visible
        let selected = store.current?.id
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:6) {
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    Text(store.scope.name).font(.system(size:20,weight:.bold)).lineLimit(1).layoutPriority(1)
                    Text("\(items.count)").foregroundStyle(Color.muted).font(.system(size:14,design:.rounded))
                }
                Spacer(minLength:12)
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").font(.system(size:12.5)).foregroundStyle(Color.muted)
                    TextField(L("搜索，或描述一下"),text:$store.query).textFieldStyle(.plain)
                        .focused($search).onSubmit { if let item = store.current { store.selected = item.id; search = false;listFocus=true } }
                    if !store.query.isEmpty {
                        Button { store.query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(L("清除"))
                    }
                }.padding(.horizontal,9).frame(height:30).frame(minWidth:130,maxWidth:210)
                    .background(Color.white.opacity(search ? 0.10 : 0.06),in:RoundedRectangle(cornerRadius:8)).help("⌘F")
                if store.scope == .modes { AdviceFilter() } else { ListOptions() }
                if store.selection.editing || !items.isEmpty {
                    Button {
                        if store.selection.editing {store.selection.reset()}
                        else {store.selection.editing=true;search=false;listFocus=true}
                    } label: {
                        Label(L(store.selection.editing ? "完成":"多选"),systemImage:store.selection.editing ? "checkmark":"checklist")
                            .lineLimit(1).minimumScaleFactor(0.78)
                    }.buttonStyle(.plain).foregroundStyle(store.selection.editing ? Color.sea:Color.ink)
                }
                if !store.selection.editing {AddMenu()}
            }.padding(.leading,23).padding(.trailing,17).padding(.top,32).padding(.bottom,14)
            RemovalBanner()
            if store.discovery != nil { DiscoveryBanner().padding(.horizontal,22).padding(.bottom,12) }
            let fresh = store.data.arrived
            if store.selection.editing {
                HStack {
                    Button(L("全选")){store.selectAllVisible();listFocus=true}.disabled(items.isEmpty)
                    Text(L("已选 %@ 个",String(store.selectedTools.count))).foregroundStyle(Color.sea)
                    Spacer()
                    Toggle(L("无运行记录"),isOn:Binding(get:{store.selection.unused},set:{_ in store.toggleUnused()}))
                        .toggleStyle(.checkbox).help(L("使用次数仅统计小令内的操作。"))
                    Button(L("清空选择")){store.selection.reset(keepingMode:true)}.disabled(store.selection.ids.isEmpty)
                }.font(.callout).controlSize(.small).lineLimit(2).minimumScaleFactor(0.8)
                    .padding(.horizontal,22).padding(.bottom,10)
            } else if let first = fresh.first, store.query.isEmpty, store.scope == .all {
                ArrivalCard(item:first,others:fresh.count-1,host:.library).padding(.horizontal,22).padding(.bottom,12)
            } else if let hint = store.searchHint {
                Text(hint).font(.callout).foregroundStyle(Color.muted).padding(.horizontal,23).padding(.bottom,9)
            } else if let tip = store.tip, store.query.isEmpty, [.all,.stars,.recent].contains(store.scope) {
                TipCard(tip:tip).padding(.horizontal,22).padding(.bottom,12)
            }
            if store.scope == .stars {
                HStack {
                    Text(store.spaceName).font(.headline).lineLimit(1)
                    Spacer()
                    if let space = store.data.currentSpace {
                        Button(L("编辑空间")) { store.editWorkspace(space) }.buttonStyle(.plain)
                    }
                    if store.order != .normal {
                        Button(L("按遥控器顺序")) { store.order = .normal }.buttonStyle(.plain).foregroundStyle(Color.sea)
                    }
                }.padding(.horizontal,23).padding(.bottom,10)
            }
            if store.scope == .modes && !store.selection.editing {
                Text(L("选中一个工具，看看能不能省掉终端窗口。你不确认就不会改。")).font(.callout).foregroundStyle(Color.muted).padding(.horizontal,23).padding(.bottom,9)
            }
            if !store.selection.editing && (store.scope == .cleanup || store.scope == .shelf) {
                Text(store.scope == .cleanup ? L("先核对用途。收起只隐藏入口，不删除文件。") : L("点“恢复显示”即可放回原来的列表。"))
                    .font(.callout).foregroundStyle(Color.muted).padding(.horizontal,23).padding(.bottom,9)
            }
            if items.isEmpty {
                emptyList
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:1) {
                            if store.isGrouped {
                                ForEach(store.grouped(items),id:\.0) { name,members in
                                    if !name.isEmpty {
                                        Text(name).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader)
                                            .padding(.leading,12).padding(.top,11).padding(.bottom,4).frame(maxWidth:.infinity,alignment:.leading)
                                    }
                                    ForEach(members) { item in ToolRow(id:item.id) { search = false; listFocus = true }.id(item.id) }
                                }
                            } else {
                                // Do not put a mutable list behind a constant section identifier.
                                ForEach(items) { item in ToolRow(id:item.id) { search = false; listFocus = true }.id(item.id) }
                            }
                        }.padding(.horizontal,11).padding(.bottom,58)
                    }.focusable().focused($listFocus).focusEffectDisabled()
                        .onKeyPress { key in
                            guard store.sheet==nil,!search else {return .ignored}
                            if key.modifiers.contains(.command),key.characters.lowercased()=="a" {
                                store.selectAllVisible();return .handled
                            }
                            if key.modifiers.contains(.command),key.characters.lowercased()=="z",store.canUndoRemoval {
                                store.undoRemoval();return .handled
                            }
                            if key.key == .delete || key.key == .deleteForward {
                                let rows=store.selection.editing ? store.selectedTools : store.current.map{[$0]} ?? []
                                if !rows.isEmpty {store.requestRemoval(rows)}
                                return .handled
                            }
                            if key.key == .upArrow || key.key == .downArrow {
                                let anchor=store.current?.id
                                store.moveSelection(by:key.key == .upArrow ? -1:1)
                                if key.modifiers.contains(.shift),let id=store.selected {
                                    store.selection.pick(id,ordered:items.map(\.id),focus:anchor,extend:true,add:key.modifiers.contains(.command))
                                }
                                return .handled
                            }
                            if key.key == .space,store.selection.editing,let current=store.current {store.pickRow(current.id);return .handled}
                            return .ignored
                        }

                        .onChange(of:selected) { _,id in if let id { proxy.scrollTo(id) } }
                }
            }
        }.frame(minWidth:430,maxWidth:.infinity,maxHeight:.infinity)
            .overlay(alignment:.bottom) { Toast() }
            .onChange(of:store.focusRequest) { _,_ in search = true; store.wantsSearch = false }
            .onAppear { if store.wantsSearch { store.wantsSearch = false; DispatchQueue.main.async { search = true } } }
            .onChange(of:items.map(\.id)) { _,ids in
                if store.selection.editing && !store.selection.ids.isSubset(of:ids) {store.selection.ids.formIntersection(ids)}
            }
            .onExitCommand {
                if store.sheet != nil { _=store.dismissPadStep() }
                else if store.selection.editing {store.selection.reset()}
                else {store.query = "";search=false}
            }
    }
}
/// Says what just happened, then goes away. Nothing is shown while there is nothing to say.
struct Toast: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let text = store.notice.isEmpty ? store.status : store.notice
        if !text.isEmpty || store.working {
            HStack(spacing:8) {
                if store.working { ProgressView().controlSize(.small) }
                Text(text.isEmpty ? L("正在查找…") : text).lineLimit(2)
            }.font(.system(size:12.5,weight:.medium)).padding(.horizontal,15).padding(.vertical,9)
                .background(Color.hoverFill,in:Capsule()).overlay(Capsule().strokeBorder(Color.white.opacity(0.10)))
                .shadow(color:.black.opacity(0.4),radius:10,y:3).padding(.horizontal,24).padding(.bottom,16)
                .allowsHitTesting(false).transition(.opacity)
        }
    }
}
/// A toolbar icon with a menu behind it.
struct ToolbarMenu<Items: View>: View {
    let icon: String
    let name: String
    var tint = Color.muted
    /// Things people do often carry their name. Others are an icon.
    var titled = false
    @ViewBuilder let items: () -> Items
    var body: some View {
        Menu(content:items) {
            HStack(spacing:4) {
                Image(systemName:icon).font(.system(size:titled ? 12 : 14,weight:.medium))
                if titled { Text(name).font(.system(size:13,weight:.medium)) }
            }.padding(.horizontal,8).frame(minWidth:30,minHeight:30).contentShape(Rectangle())
        }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(tint).help(name).accessibilityLabel(name)
    }
}
struct AddMenu: View {
    @EnvironmentObject var store: Store
    var body: some View {
        ToolbarMenu(icon:"plus",name:L("添加"),tint:.ink,titled:true) {
            Button(L("新建工作空间…")) { store.editWorkspace(nil) }
            Button(L("分享工具包…")) { store.present(.exportKit(nil)) }
            Button(L("导入工具包…")) { store.openKitPicker() }
            Divider()
            Button(L("发现 AI 工具")) { store.findProjects() }.disabled(store.sweepTask != nil || store.working)
            Button(L("选择文件或应用…")) { store.pickFiles() }
            Button(L("自动查找工具")) { store.startSweep() }.disabled(store.sweepTask != nil || store.working)
            Button(L("把几个步骤连起来…")) { store.sheet = .flow(Tool.workflow("",steps:[],category:L("工作流"))) }
            Divider()
            Button(L("重新扫描")) { store.scan() }.disabled(store.working || store.sweepTask != nil)
            Menu(L("导入与导出")) {
                Button(L("导入工具清单…")) { store.loadFile(manifest:true) }
                Button(L("导入按键布局…")) { store.loadFile(manifest:false) }
                Divider()
                Button(L("导出常用按键…")) { store.exportLayout(favorites:true) }
                Button(L("导出全部按键…")) { store.exportLayout(favorites:false) }
            }
        }
    }
}
struct ToolRow: View {
    @EnvironmentObject var store: Store
    let id: UUID
    let focusList: () -> Void
    private var chosen: Bool {store.selection.editing ? store.selection.ids.contains(id):store.rowIsSelected(id)}
    private func pick() {
        let flags=NSEvent.modifierFlags
        store.pickRow(id,extend:flags.contains(.shift),add:flags.contains(.command))
        focusList()
    }
    @State private var hover = false
    var body: some View {
        if let current = store.currentRecord(id) { row(current) }
    }
    private func row(_ item: Tool) -> some View {
        HStack(spacing:12) {
            if store.selection.editing {
                Image(systemName:chosen ? "checkmark.square.fill":"square")
                    .font(.system(size:16)).foregroundStyle(chosen ? Color.sea : Color.muted)
            }
            Glyph(item:item,size:32,on:store.live(item).active)
            VStack(alignment:.leading,spacing:3) {
                Text(verbatim:LocaleSettings.label(item.title)).font(.system(size:13.5,weight:.medium)).lineLimit(1).truncationMode(.middle)
                if store.scope == .modes {
                    let kind = store.facts[item.id]?.advice ?? .unknown
                    HStack(spacing:7) {
                        Label(L(kind.title),systemImage:kind.icon).foregroundStyle(kind.color)
                        Text("·")
                        Text(L(item.mode.title)).foregroundStyle(Color.muted)
                    }.font(.system(size:12)).lineLimit(1)
                } else if store.showsUsage { UsageLine(item:item) }
                else { Text(store.about(item)).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle).help(store.about(item)) }
            }.frame(maxWidth:.infinity,alignment:.leading)
            if !store.selection.editing && hover && !item.isArchived && store.scope != .cleanup {
                SmallButton(icon:store.data.isPinned(item) ? "star.fill" : "star",name:store.data.isPinned(item) ? L("移出常用") : L("加入常用")) { store.toggle(item) }
            }
            if store.scope != .cleanup && store.scope != .shelf && store.live(item).notable { Indicator(value:store.live(item)) }
            if store.selection.editing {
                if store.data.isPinned(item) { Image(systemName:"star.fill").foregroundStyle(Color.sea).accessibilityLabel(L("常用")) }
            } else if store.scope == .modes {
                Button(L("查看建议")) { store.selected = item.id }.buttonStyle(ActionStyle(primary:false,height:27))
            } else if item.isArchived || store.scope == .cleanup {
                Button(item.isArchived ? L("恢复显示") : L("收起")) { store.shelve(item) }.buttonStyle(ActionStyle(primary:false,height:27))
                    .disabled(!item.isArchived && (store.active(item) || store.data.referenced(item)))
            } else {
                LiveAction(item:item,compact:true).frame(width:store.offersBoth(item) ? 112 : LocaleSettings.compact ? 76 : 108,height:27).clipShape(RoundedRectangle(cornerRadius:7))
            }
        }.padding(.horizontal,12).frame(height:store.showsUsage && store.suggestion(item) != nil ? 74 : 50)
            .background(Color.white.opacity(chosen ? 0.08 : hover ? 0.035 : 0),in:RoundedRectangle(cornerRadius:10))
            .contentShape(Rectangle()).onTapGesture {pick()}
            .accessibilityElement(children:.contain).accessibilityLabel(item.title + " · " + L(store.live(item).title))
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityAction {pick()}
            .accessibilityAction(named:Text(L(store.selection.editing ? "多选":"显示详情"))) { pick() }
            .onHover { hover = $0 }.help(compactPath(item.path))
            .contextMenu {
                if store.selection.editing {
                    Button(L("移除或删除…"),role:.destructive) {store.requestRemoval(chosen ? store.selectedTools : [item])}
                } else {
                Button(L("多选")) {store.selection.editing=true;store.pickRow(item.id);focusList()}
                Button(item.isArchived ? L("恢复显示") : L("收起此项")) { store.shelve(item) }
                Button(store.data.isPinned(item) ? L("移出常用") : L("加入常用")) { store.toggle(item) }
                if !item.isWorkflow { Button(L("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.path)]) } }
                Button(L("编辑…")) { store.sheet = .edit(item) }.disabled(store.busy(item))
                Divider()
                Button(L("移除或删除…"),role:.destructive) { store.remove(item) }
                }
            }
    }
}

extension Store {
    /// Dates and counts appear only where the user is sorting or cleaning up by them.
    var showsUsage: Bool { [.recent,.cleanup,.shelf].contains(scope) || (scope != .modes && ![.normal,.name].contains(order)) }
}
extension Live {
    /// States worth a label in a list. The rest is available in the detail column.
    var notable: Bool { ![.idle,.success,.unprobed,.unknown].contains(self) }
}
struct ListOptions: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let order = store.scope == .recent ? ToolOrder.recent : store.order
        ToolbarMenu(icon:"line.3.horizontal.decrease",name:L("显示与排序"),tint:store.kind == .all && store.order == .normal ? .muted : .ink) {
            Picker(L("显示"),selection:$store.kind) {
                ForEach(FilterType.allCases,id:\.self) { Text(L($0.rawValue)).tag($0) }
            }.pickerStyle(.inline)
            Picker(L("排序"),selection:Binding(get:{ order },set:{ store.order = $0; store.selected = store.visible.first?.id })) {
                ForEach(ToolOrder.allCases,id:\.self) { choice in Text(store.scope == .stars && choice == .normal ? L("按遥控器顺序") : L(choice.rawValue)).tag(choice) }
            }.pickerStyle(.inline).disabled(store.scope == .recent)
            Divider()
            Button(L("统一名称")) { store.sheet = .names }
        }
    }
}
