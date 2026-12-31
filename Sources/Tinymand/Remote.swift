import SwiftUI
import HubCore

struct Wordmark: View {
    var size: CGFloat = 17
    var body: some View {
        HStack(spacing:9) {
            Image(nsImage:Orbit.mark).resizable().frame(width:size+3,height:size+3)
                .foregroundStyle(Color.sea)
            Text(L("小令")).font(.system(size:size,weight:.semibold))
        }.accessibilityElement(children:.ignore).accessibilityLabel(L("小令"))
    }
}
/// An original series of fine sine curves drawn at the current display resolution.
struct SignalField: View {
    var body: some View {
        Canvas { ctx,rect in
            let width = rect.width, height = rect.height
            for i in 0..<17 {
                var line = Path()
                for j in 0...175 {
                    let x = Double(j)/175
                    let t = Double(i)/16
                    let amp = sin(x * .pi) * (0.23 + 0.07 * cos(11*x))
                    let y = 0.52 + amp * sin(x*17 + t*2.2) + cos(x*8 + 1.2)*0.085 + (t-0.5)*0.10
                    let p = CGPoint(x:x*width, y:y*height)
                    if j == 0 { line.move(to:p) } else { line.addLine(to:p) }
                }
                ctx.stroke(line, with:.linearGradient(Gradient(colors:[.clear,.sea.opacity(0.3),.sea.opacity(0.72),.sea.opacity(0.17),.clear]),
                    startPoint:.zero,endPoint:CGPoint(x:width,y:0)), lineWidth:i == 9 ? 0.95 : 0.38)
            }
        }.allowsHitTesting(false)
    }
}
/// The pad under the menu-bar icon: search on top, six keys, and whatever is running.
struct Remote: View {
    static var width: CGFloat { LocaleSettings.compact || LocaleSettings.code == "en" ? 360 : 412 }
    @EnvironmentObject var store: Store
    @State var query = ""
    @State var browsing = false
    @State private var recent = false
    @State var editing = false
    @State private var page = 0
    @State private var marked: UUID?
    @State private var keyFrames = [UUID:CGRect]()
    @State private var pageFrames = [Int:CGRect]()
    @GestureState private var dragging:DragLocation?
    private struct DragLocation:Equatable {
        let key:UUID
        let point:CGPoint
    }
    @State private var drop = false
    @FocusState private var typing: Bool

    private func add() { store.from(.pad) { store.bring(); store.pickFiles(toPad:true) } }
    private func reset(_ keepSpot: Bool = false) {
        query = ""; browsing = false; recent = false; editing = false; page = 0; marked = nil; typing = true
        if !keepSpot { store.spot = nil }
    }
    private var searching: Bool { !query.trimmingCharacters(in:.whitespaces).isEmpty }
    private var found: Store.Found { store.padSearch(query) }
    /// The tool Spotlight or a widget asked for. Typing goes on to a normal search.
    private var spotted: Tool? { searching ? nil : store.spot.flatMap { id in store.data.items.first { $0.id == id } } }
    private var listing: Bool { searching || browsing || spotted != nil }
    private var rows: [Tool] { searching ? found.items : spotted.map { [$0] } ?? sections.flatMap(\.1) }
    var body: some View {
        Group {
            if store.host == .pad, let panel = store.sheet {
                PanelContent(panel:panel).id(panel.id).environment(\.padWidth,Self.width)
            } else if store.data.needsWelcome == true {
                Onboarding().padding(20)
            } else { deck }
        }
        .frame(width:Self.width).foregroundStyle(Color.ink).tint(.sea)
        .background {
            Color.canvas.opacity(0.9).ignoresSafeArea()
        }
        .overlay { if drop { RoundedRectangle(cornerRadius:15).stroke(Color.sea,lineWidth:3).padding(1.5).allowsHitTesting(false) } }
        .dropDestination(for:URL.self) { urls,_ in
            guard !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            store.from(.pad) { store.addFiles(urls,toPad:true) }
            reset(); return true
        } isTargeted: { drop = $0 }
        .preferredColorScheme(.dark)
        .onChange(of:store.data.activeSpace) { reset() }
        .onChange(of:editing) { if !editing { keyFrames = [:]; pageFrames = [:] } }
        .onChange(of:store.padOpened) { reset(true) }
        .onExitCommand {
            if store.dismissPadStep() { return }
            if listing || editing { reset() } else { store.closeRemote?() }
        }
    }
    private var deck: some View {
        VStack(alignment:.leading,spacing:0) {
            header.padding(.horizontal,12).padding(.top,12).padding(.bottom,10)
            if !editing {
                VStack(spacing:7) {
                    HStack(spacing:9) {
                        SpaceMenu(compact:true,didChoose:{ reset() })
                        Spacer(minLength:0)
                        Button { store.refreshStatus() } label: {
                            Label(store.manualRefresh ? L("刷新中…") : L("刷新状态"),systemImage:"arrow.clockwise")
                                .font(.system(size:12,weight:.medium)).lineLimit(1)
                        }.foregroundStyle(Color.muted).buttonStyle(.plain).disabled(store.manualRefresh).fixedSize()
                    }
                    WorkspaceActions(compact:true)
                }.padding(.horizontal,12).padding(.bottom,11)
            }
            if store.discovery != nil { DiscoveryBanner(compact:true).padding(.horizontal,12).padding(.bottom,10) }
            if !editing && (!listing || store.completedResult != nil) { news }
            if editing { keys }
            else if searching {
                if let hint = found.hint { Text(hint).font(.system(size:11.5)).foregroundStyle(Color.muted).lineLimit(1).padding(.horizontal,16).padding(.bottom,6) }
                list([("",found.items)])
            }
            else if let spotted { list([("",[spotted])]) }
            else if browsing { list(sections) }
            else { keys }
            if !store.notice.isEmpty {
                Text(store.notice).font(.system(size:12,weight:.medium)).foregroundStyle(Color.ink).lineLimit(2)
                    .fixedSize(horizontal:false,vertical:true).padding(.horizontal,16).padding(.bottom,10)
            }
            Rule()
            footer.padding(.horizontal,8).frame(height:42)
        }.onAppear { typing = true }
    }

    /// What needs a look right now. A failure comes before something new.
    @ViewBuilder private var news: some View {
        let fresh = store.data.arrived
        if let result = store.completedResult, store.currentRecord(result.run.id)?.resultLocation == result.run.location {
            ResultCard(result:result).padding(.horizontal,12).padding(.bottom,10)
        } else if let record = store.trouble { TroubleCard(record:record).padding(.horizontal,12).padding(.bottom,10) }
        else if let first = fresh.first { ArrivalCard(item:first,others:fresh.count-1).padding(.horizontal,12).padding(.bottom,10) }
    }

    // MARK: Top and bottom
    @ViewBuilder private var header: some View {
        if editing {
            HStack {
                VStack(alignment:.leading,spacing:2) {
                    Text(L("编辑按键")).font(.system(size:14,weight:.semibold))
                    Text(L("拖动或用箭头排序，拖到页码可跨页")).font(.system(size:11.5)).foregroundStyle(Color.muted)
                }
                Spacer()
                Button(L("完成")) { editing = false; typing = true }.buttonStyle(ActionStyle(height:28)).keyboardShortcut(.defaultAction)
            }.padding(.leading,4).frame(height:34)
        } else {
            HStack(spacing:6) {
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").font(.system(size:13)).foregroundStyle(Color.muted)
                    TextField(L("搜索，或描述一下"),text:$query).textFieldStyle(.plain).font(.system(size:13.5)).focused($typing)
                        .onSubmit(runMarked)
                        .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
                    if searching {
                        Button { query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(L("清除"))
                    }
                }.padding(.horizontal,10).frame(height:32).background(Color.white.opacity(0.07),in:RoundedRectangle(cornerRadius:9))
                Button { store.makeTool() } label: {
                    HStack(spacing:4) {
                        Image(systemName:"wand.and.stars")
                        Text(L("做别的工具")).lineLimit(1).minimumScaleFactor(0.78)
                    }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.sea)
                        .padding(.horizontal,5).frame(maxWidth:LocaleSettings.compact ? 96 : 125,minHeight:30)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Menu {
                    if !store.data.pinned.isEmpty { Button(L("编辑按键")) { query = ""; browsing = false; recent = false; editing = true } }
                    Button(L("添加工具…")) { add() }
                    Button(L("新建工作空间…")) { store.editWorkspace(nil) }
                    Button(L("导入工具包…")) { store.openKitPicker() }
                    Button(L("发现 AI 工具")) { store.findProjects() }.disabled(store.sweepTask != nil || store.working)
                    if let task = store.sweepTask { Button(L("停止查找")) { task.cancel() } }
                    else { Button(L("重新扫描")) { store.scan() }.disabled(store.working) }
                    Button(L("自动查找工具")) { store.startSweep() }.disabled(store.sweepTask != nil || store.working)
                    Button(L("刷新运行状态")) { store.refreshStatus() }
                    Divider()
                    Button(L("运行历史")) { store.from(.pad) { store.present(.history) } }
                    LanguagePicker()
                    Button(L("设置…")) { store.openSettings?() }
                    Divider()
                    Button(L("退出小令")) { NSApp.terminate(nil) }
                } label: { Image(systemName:"ellipsis").frame(width:22,height:28) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.muted).help(L("更多")).accessibilityLabel(L("更多"))
            }
        }
    }
    private var footer: some View {
        HStack(spacing:0) {
            if editing { addKey.padding(.leading,8) }
            else if listing { FootButton(L("返回"),icon:"chevron.left") { reset() } }
            else if !store.data.items.isEmpty {
                FootButton(L("全部工具")) { recent = false; browsing = true }
                if !store.recentKeys.isEmpty {
                    FootButton(L("最近使用"),icon:"clock") { recent = true; browsing = true }
                }
            }
            Spacer(minLength:0)
            FootButton(L("管理中心")) { store.show() }
        }
    }

    // MARK: Keys
    @ViewBuilder private var keys: some View {
        let all = store.data.pinned
        let pages = max(1,(all.count+5)/6), current = min(page,pages-1)
        let shown = Array(all.dropFirst(current*6).prefix(6))
        if shown.isEmpty {
            if let space = store.data.currentSpace {
                VStack(spacing:12) {
                    Text(L("这个空间还没有按键")).font(.headline)
                    if store.data.items.contains(where:{ !$0.isArchived }) {
                        Button(L("选择工具")) { store.editWorkspace(space) }.buttonStyle(ActionStyle())
                    } else {
                        Button(L("添加工具…")) { add() }.buttonStyle(ActionStyle())
                    }
                }.padding(24).frame(maxWidth:.infinity)
            } else if store.discovery?.running != true || !store.data.items.isEmpty { empty.padding(.horizontal,20).padding(.top,14).padding(.bottom,24).frame(maxWidth:.infinity) }
        } else {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:8) {
                ForEach(shown) { item in
                    if editing {
                        movable(item,visible:shown)
                    } else { KeyTile(item:item,editing:false) }
                }
            }.padding(.horizontal,12).padding(.bottom,pages > 1 ? 4 : 12)
            if pages > 1 { dots(current,pages) }
        }
        let others = store.data.items.filter { tool in store.active(tool) && !shown.contains { $0.id == tool.id } }
        if !editing && !others.isEmpty { list([(L("正在运行"),others)]) }
    }
    /// All drag coordinates stay in the pad, including a drop on a different page.
    /// No file URLs, tool identifiers or paths are written to a system pasteboard.
    private func movable(_ item:Tool,visible:[Tool]) -> some View {
        let selected = dragging?.key == item.id
        let target = dragging.map { keyFrames[item.id]?.contains($0.point) == true } ?? false
        let dragValue = store.dragValue(item)
        return KeyTile(item:item,editing:true)
            .onGeometryChange(for:CGRect.self,of:{ $0.frame(in:.global) }) { keyFrames[item.id] = $0 }
            .overlay(alignment:.top) {
                Color.clear.frame(height:61).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:5,coordinateSpace:.global)
                        .updating($dragging) { value,state,_ in state = DragLocation(key:item.id,point:value.location) }
                        .onEnded { value in
                            if let destination = pageFrames.first(where:{ $0.value.contains(value.location) })?.key {
                                if store.reorder([dragValue],to:destination*6) { page = destination }
                            } else if let other = visible.first(where:{ keyFrames[$0.id]?.contains(value.location) == true }),
                                      let offset = store.data.pinned.firstIndex(where:{ $0.id == other.id }) {
                                _ = store.reorder([dragValue],to:offset)
                            }
                        })
                    .onTapGesture { store.from(.pad) { store.present(.key(item)) } }
                    .accessibilityHidden(true)
            }
            .overlay { RoundedRectangle(cornerRadius:16).stroke(target ? Color.sea : Color.clear,lineWidth:2).allowsHitTesting(false) }
            .opacity(selected ? 0.6 : 1)
            .onKeyPress(.leftArrow) { store.moveByKey(item,-1); return .handled }
            .onKeyPress(.rightArrow) { store.moveByKey(item,1); return .handled }
    }
    private func dots(_ current: Int, _ pages: Int) -> some View {
        HStack(spacing:2) {
            SmallButton(icon:"chevron.left",name:L("上一页")) { page = current-1 }.disabled(current == 0).opacity(current == 0 ? 0.3 : 1)
            let first = max(0,min(current-3,pages-7))
            ForEach(first..<min(first+7,pages),id:\.self) { i in
                Button { page = i } label: {
                    if editing {
                        Text(String(i+1)).font(.system(size:11,weight:.medium))
                            .frame(width:26,height:24).background(Color.white.opacity(i == current ? 0.2 : 0.05),in:Capsule())
                            .contentShape(Rectangle())
                    } else {
                        Circle().fill(i == current ? Color.ink : Color.white.opacity(0.25)).frame(width:6,height:6).frame(width:16,height:24).contentShape(Rectangle())
                    }
                }.buttonStyle(.plain)
                    .onGeometryChange(for:CGRect.self,of:{ $0.frame(in:.global) }) { pageFrames[i] = $0 }
                    .overlay { Capsule().stroke(dragging.map { pageFrames[i]?.contains($0.point) == true } == true ? Color.sea : Color.clear,lineWidth:2).allowsHitTesting(false) }
                    .accessibilityLabel(L("第 %@ 页",String(i+1))).accessibilityAddTraits(i == current ? .isSelected : [])
            }
            SmallButton(icon:"chevron.right",name:L("下一页")) { page = current+1 }.disabled(current == pages-1).opacity(current == pages-1 ? 0.3 : 1)
        }.frame(maxWidth:.infinity).padding(.bottom,8)
    }

    // MARK: Lists
    private var sections: [(String,[Tool])] {
        if recent { return [(L("最近使用"),store.recentKeys)] }
        return store.grouped(store.data.items.filter { !$0.isArchived || store.active($0) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
    }
    @ViewBuilder private func list(_ groups: [(String,[Tool])]) -> some View {
        let rows = groups.flatMap(\.1), titles = groups.filter { !$0.0.isEmpty }.count
        let picks = listing
        let chosen = picks ? (rows.first { $0.id == marked } ?? rows.first)?.id : nil
        if rows.isEmpty {
            VStack(spacing:10) {
                Text(L("没有找到相符的工具")).foregroundStyle(Color.muted)
                Button(L("添加工具…")) { add() }.buttonStyle(ActionStyle(primary:false,height:28))
            }.font(.system(size:13)).frame(maxWidth:.infinity).padding(.vertical,30)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        ForEach(groups.indices,id:\.self) { i in
                            if !groups[i].0.isEmpty {
                                Text(groups[i].0).font(.system(size:11.5,weight:.semibold)).foregroundStyle(Color.muted)
                                    .padding(.leading,8).frame(height:26,alignment:.center)
                            }
                            ForEach(groups[i].1) { item in PadRow(item:item,chosen:item.id == chosen) { marked = item.id }.id(item.id) }
                        }
                    }.padding(.horizontal,8)
                }.frame(height:min(picks ? 344 : 150,CGFloat(rows.count)*PadRow.height + CGFloat(titles)*26)).padding(.bottom,8)
                    .onChange(of:marked) { _,id in if let id { proxy.scrollTo(id) } }
            }
        }
    }
    private func step(_ delta: Int) -> KeyPress.Result {
        guard listing else { return .ignored }
        let rows = rows
        guard !rows.isEmpty else { return .handled }
        let now = rows.firstIndex { $0.id == marked } ?? 0
        marked = rows[min(rows.count-1,max(0,now+delta))].id
        return .handled
    }
    private func runMarked() {
        guard listing else { return }
        let rows = rows
        guard let item = rows.first(where:{ $0.id == marked }) ?? rows.first else { return }
        // Return starts things. Stopping stays a deliberate click on the button.
        if store.control(item) == .openPage { store.requestPage(item); return }
        if store.active(item) || store.offersBoth(item) { store.show(item); return }
        reset()
        store.from(.pad) { store.remoteAction(item) }
    }

    // MARK: Nothing on the pad yet
    @ViewBuilder private var empty: some View {
        VStack(spacing:13) {
            SignalField().frame(height:54).accessibilityHidden(true)
            Text(L("把常用的工具放到这里，点一下就能用")).font(.system(size:14,weight:.semibold)).multilineTextAlignment(.center)
            if store.data.items.isEmpty {
                HStack {
                    Button(L("自动查找工具")) { store.startSweep() }.buttonStyle(ActionStyle())
                    Button(L("自己选择…")) { add() }.buttonStyle(ActionStyle(primary:false))
                }
                Text(L("也可以把文件或应用拖到菜单栏的图标上")).font(.system(size:11.5)).foregroundStyle(Color.muted)
            } else {
                if !Starter.pick(store.data,facts:store.facts).isEmpty {
                    Button(L("帮我挑几个放好")) { store.fillPad() }.buttonStyle(ActionStyle())
                }
                addKey
            }
        }
    }
    private var addKey: some View {
        Menu {
            ForEach(store.categories,id:\.self) { name in
                let choices = store.data.items.filter { $0.category == name && !store.data.isPinned($0) && !$0.isArchived }
                if !choices.isEmpty {
                    Menu(L(name)) {
                        ForEach(choices) { item in
                            Button(item.title + " · " + item.folderName) { store.toggle(item); page = max(0,(store.data.pinned.count-1)/6) }
                        }
                    }
                }
            }
            Divider()
            Button(L("选择其他文件…")) { add() }
        } label: { Label(L("添加按键"),systemImage:"plus") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.link)
    }
}
struct FootButton: View {
    let title: String
    let icon: String?
    let tap: () -> Void
    @State private var hover = false
    init(_ title: String, icon: String? = nil, tap: @escaping () -> Void) { self.title = title; self.icon = icon; self.tap = tap }
    var body: some View {
        Button(action:tap) {
            HStack(spacing:5) {
                if let icon { Image(systemName:icon).font(.system(size:10,weight:.semibold)) }
                Text(title).lineLimit(1).minimumScaleFactor(0.72)
            }.font(.system(size:12.5)).padding(.horizontal,8).frame(height:28)
                .background(hover ? Color.white.opacity(0.09) : .clear,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(hover ? Color.ink : .muted).onHover { hover = $0 }
    }
}
/// One tool in a pad list. The button says what it does, and a click on the row only marks it.
struct PadRow: View {
    static let height: CGFloat = 46
    @EnvironmentObject var store: Store
    let item: Tool
    var chosen: Bool
    let mark: () -> Void
    @State private var hover = false
    private var width: CGFloat { store.offersBoth(item) ? 116 : LocaleSettings.compact ? 80 : 116 }
    private var tone: Double { chosen ? 0.09 : hover ? 0.05 : 0 }
    var body: some View {
        content.padding(.horizontal,8).frame(height:Self.height)
            .background(Color.white.opacity(tone),in:RoundedRectangle(cornerRadius:9))
            .contentShape(Rectangle()).onTapGesture(perform:mark).onHover { hover = $0 }
            .help(item.title + "\n" + compactPath(item.path))
            .accessibilityElement(children:.contain).accessibilityLabel(item.title + " · " + L(store.live(item).title))
            .contextMenu {
                if store.canOfferClose(item) { Button(store.webCloseTitle(item)) { store.closeWeb(item) } }
                if let location = item.resultLocation, !store.pending(item) { Button(location.button) { store.revealResult(item.id,location) } }
                Button(L("显示详情")) { store.show(item) }
                Button(store.data.isPinned(item) ? L("移出常用") : L("放到遥控器")) { store.toggle(item) }
            }
    }
    private var content: some View {
        HStack(spacing:10) {
            Glyph(item:item,size:30,on:store.live(item).active)
            VStack(alignment:.leading,spacing:2) {
                Text(item.title).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                if store.live(item).notable { Indicator(value:store.live(item)) }
                else { Text(store.about(item)).font(.system(size:11.5)).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle) }
            }.frame(maxWidth:.infinity,alignment:.leading)
            LiveAction(item:item,compact:true,host:.pad).frame(width:width,height:26).clipShape(RoundedRectangle(cornerRadius:7))
        }
    }
}
/// Name and icon of one key. Everything else is in the full editor.
struct KeyEditor: View {
    @EnvironmentObject var store: Store
    @State var item: Tool
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:12) {
                Glyph(item:item,size:40)
                VStack(alignment:.leading,spacing:3) {
                    Text(L("编辑按键")).font(.system(size:14,weight:.semibold))
                    Text(item.title).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                }
            }
            TextField(L("按键上显示的名称"),text:Binding(get:{ item.keyTitle ?? "" },set:{ item.keyTitle = $0 }),prompt:Text(item.title)).textFieldStyle(.roundedBorder)
                .accessibilityLabel(L("按键上显示的名称"))
            SymbolGrid(item:$item,columns:8)
            HStack {
                Button(L("更多设置…")) { store.present(.edit(item)) }.buttonStyle(.plain).foregroundStyle(Color.muted)
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("保存")) { save() }.buttonStyle(ActionStyle()).keyboardShortcut(.defaultAction)
            }.padding(.top,3)
        }.padding(18).sheetWidth(360)
    }
    private func save() {
        store.restyle(item); store.sheet = nil
    }
}
struct SymbolGrid: View {
    @Binding var item: Tool
    let columns: Int
    var body: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.fixed(32),spacing:columns > 8 ? 5 : 9),count:columns),alignment:.leading,spacing:5) {
            ForEach(keySymbols,id:\.self) { name in
                let on = item.symbol == name
                Button { item.keySymbol = item.keySymbol == name ? nil : name } label: {
                    Image(systemName:name).font(.system(size:14)).frame(width:32,height:30)
                        .foregroundStyle(on ? Color.canvas : .muted)
                        .background(on ? Color.ink : .white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
/// One key. The sign says which tool it is, the last line says what a press does. A key that is on lights up as a whole.
struct KeyTile: View {
    @EnvironmentObject var store: Store
    let item: Tool
    var editing: Bool
    static let height: CGFloat = 108
    private static let small = Font.system(size:12)
    @State private var hover = false
    private func editKey() { store.from(.pad) { store.present(.key(item)) } }
    var body: some View {
        if let current = store.currentRecord(item.id) { tile(current) }
    }
    private func tile(_ item: Tool) -> some View {
        let value = store.live(item), both = store.offersBoth(item) && !editing, on = value.active && !editing
        let intent = store.control(item)
        let first = store.shouldReview(item,intent:intent)
        let badge = store.sourceBadge(item)
        let suffix = badge.map { " · " + $0 } ?? ""
        let summary = !editing && !store.busy(item) && !value.active && value != .closing ?
            store.lastStart(item.id).map { RunSummary($0,item:item) } : nil
        let last = summary.map { "\n" + $0.spoken } ?? ""
        let spokenTitle = item.displayKey + suffix
        let actionText = editing ? L("编辑按键") : both ? L("查看服务详情") : store.actionTitle(item)
        let hint = actionText + " · " + item.title + suffix + last + "\n" + compactPath(item.path)
        let press: () -> Void = {
            store.from(.pad) {
                if both { store.show(item) }
                else { store.pressShown(item,intent:intent,reviewOnly:first,pad:true) }
            }
        }
        return ZStack(alignment:.bottom) {
            Button { if editing { editKey() } else { press() } } label: {
                keyContent(item,value:value,both:both,on:on,first:first,badge:badge,summary:summary)
            }.buttonStyle(KeySurface(hover:hover,on:on))
                .help(hint)
                .accessibilityLabel(spokenTitle + "，" + L(value.title) + "，" + actionText + last)
                .disabled((editing && store.busy(item)) || (!editing && store.control(item) == .wait))
            if !editing && store.canOfferClose(item) {
                HStack {
                    Spacer()
                    Button { store.from(.pad) { store.closeWeb(item) } } label: {
                        Text(store.webCloseTitle(item)).font(.system(size:11,weight:.medium))
                            .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,5).frame(maxWidth:52,minHeight:24)
                            .background((on ? Color.litInk : .ink).opacity(0.09),in:Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain).foregroundStyle(on ? Color.litInk : .ink)
                        .accessibilityLabel(item.displayKey + " · " + store.webCloseTitle(item))
                }.padding(.trailing,6).padding(.bottom,5)
            }
            if both {
                HStack(spacing:14) {
                    word(L("启动")) { store.perform(item) }
                    word(L(item.stopName)) { store.perform(item,action:.stop) }
                    Spacer(minLength:0)
                }.padding(.horizontal,11).padding(.bottom,7)
            }
            if editing {
                HStack(spacing:0) {
                    SmallButton(icon:"chevron.left",name:L("前移")) { store.moveByKey(item,-1) }
                        .disabled(store.data.pinned.first?.id == item.id)
                    SmallButton(icon:"minus.circle",name:L("移出常用")) { store.toggle(item) }
                    SmallButton(icon:"chevron.right",name:L("后移")) { store.moveByKey(item,1) }
                        .disabled(store.data.pinned.last?.id == item.id)
                }.padding(.bottom,1)
            }
        }.onHover { hover = $0 }.contextMenu {
            Text(item.title)
            Button(store.actionTitle(item)) { press() }
            if item.localPage == nil && !store.pending(item) && !store.busy(item) && item.stopPath != nil && !store.online.contains(item.id) {
                Button(L("停止服务…")) { store.perform(item,action:.stop) }
            }
            Divider()
            Button(L("显示详情")) { store.show(item) }
            Button(L("编辑按键…")) { editKey() }.disabled(store.busy(item))
            if store.canOfferClose(item) { Button(store.webCloseTitle(item)) { store.closeWeb(item) } }
            if let location = item.resultLocation, !store.pending(item) { Button(location.button) { store.revealResult(item.id,location) } }
            Button(store.data.isPinned(item) ? L("移出常用") : L("加入常用")) { store.toggle(item) }
        }
    }
    private func keyContent(_ item:Tool,value:Live,both:Bool,on:Bool,first:Bool,badge:String?,summary:RunSummary?) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.top,spacing:4) {
                Glyph(item:item,size:summary == nil ? 30 : 25,on:on)
                Spacer(minLength:0)
                if let summary {
                    VStack(alignment:.trailing,spacing:2) {
                        if item.isService && value != .success && value != .failure && value != .idle {
                            Text(L(value.title)).font(.system(size:10,weight:.medium))
                                .foregroundStyle(value.tint).lineLimit(1).minimumScaleFactor(0.7)
                        } else {
                            let outcome = summary.record.outcome
                            HStack(spacing:3) {
                                Image(systemName:outcome.symbol).font(.system(size:9,weight:.bold))
                                Text(L(outcome.rawValue)).font(.system(size:10.5,weight:.semibold))
                            }.foregroundStyle(outcome.color).lineLimit(1).minimumScaleFactor(0.68)
                        }
                        Text(verbatim:LocaleSettings.label(RunTime.brief(summary.record.began)))
                            .font(.system(size:10)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.72).foregroundStyle(Color.muted)
                    }.layoutPriority(1)
                } else if !editing && value.notable && value != .offline && value != .failure { state(value) }
                else if !editing,let badge {
                    Text(badge).font(.system(size:10,weight:.medium)).foregroundStyle(on ? Color.litMuted : .muted)
                        .frame(maxWidth:55,alignment:.trailing).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength:4)
            Text(verbatim:LocaleSettings.label(item.displayKey)).font(.system(size:13,weight:.semibold)).foregroundStyle(on ? Color.litInk : .ink).lineLimit(1).minimumScaleFactor(0.85).truncationMode(.middle)
            if let status = summary?.state {
                HStack(spacing:3) {
                    Image(systemName:"doc").font(.system(size:10))
                    Text(L(status.key)).font(.system(size:11,weight:.medium)).lineLimit(1).minimumScaleFactor(0.72)
                }.foregroundStyle(status.color).frame(height:15)
            } else if summary != nil, let badge {
                Text(badge).font(.system(size:10)).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).frame(height:15)
            } else if !editing {
                Color.clear.frame(height:15).accessibilityHidden(true)
            }
            Group {
                if editing || both { Text(" ") }
                else if value == .failure && summary != nil && !first && store.control(item) == .run {
                    Text(L("重试")).foregroundStyle(Color.warn)
                } else if value == .failure && !first && store.control(item) == .run {
                    ViewThatFits(in:.horizontal) { Text(L(value.title) + " · " + L("重试")); Text(L("重试")) }.foregroundStyle(Color.warn)
                } else { Text(store.actionTitle(item)).foregroundStyle(on ? (hover ? Color.litInk : .litMuted) : hover ? .ink : .muted) }
            }.font(Self.small).lineLimit(1).minimumScaleFactor(0.77)
                .padding(.trailing, !editing && store.canOfferClose(item) ? 48 : 0).padding(.top,1)
        }.padding(.horizontal,10).padding(.vertical,9).frame(maxWidth:.infinity,alignment:.leading).frame(height:editing ? 94 : Self.height).contentShape(Rectangle())
    }
    /// The words when they fit beside the sign, otherwise just the light.
    private func state(_ value: Live) -> some View {
        ViewThatFits(in:.horizontal) {
            Text(L(value.title)).font(.system(size:11,weight:.medium)).lineLimit(1).fixedSize()
            Circle().frame(width:7,height:7)
        }.foregroundStyle(value.active ? Color.litGold : value.tint).padding(.top,3)
    }
    private func word(_ text: String, _ act: @escaping () -> Void) -> some View {
        Button { store.from(.pad,act) } label: { Text(text).font(.system(size:12,weight:.medium)).frame(height:22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Color.link).accessibilityLabel(item.displayKey + " · " + text)
    }
}
struct KeySurface: ButtonStyle {
    let hover: Bool
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(on ? Color.lit.opacity(hover ? 1 : 0.96) : .white.opacity(hover ? 0.12 : 0.07),in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
