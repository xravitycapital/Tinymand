import SwiftUI
import HubCore

extension Store {
    var tip: Tip? { once("tip") { nextTip } }
    private var nextTip: Tip? {
        guard discovery == nil, !facts.isEmpty else { return nil }
        return Tip.next(data,facts:facts,quiet:quietCount,untidy:data.items.filter { suggestion($0) != nil }.count,untraced:traceable,dismissed:dismissedTips)
    }
    func dismiss(_ tip: Tip) {
        dismissedTips.insert(tip.id)
        UserDefaults.standard.set(dismissedTips.sorted(),forKey:"dismissedTips")
    }
    func fillPad() {
        let n = data.pin(Starter.pick(data,facts:facts))
        guard n > 0 else { return }
        save(); refreshFacts()
        tell(L("已放好 %@ 个按键，在右上角“⋯”里可以更换。",String(n)),seconds:8)
    }
    /// A paired start and stop script without a port. Tinymand cannot tell which one applies, so it offers both.
    func offersBoth(_ item: Tool) -> Bool { control(item) == .guidance && item.stopPath != nil && !busy(item) }
}

/// A single, dismissible suggestion above the list.
struct TipCard: View {
    @EnvironmentObject var store: Store
    let tip: Tip
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:icon).foregroundStyle(Color.muted).frame(width:18)
            Text(text).lineLimit(2).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:8)
            Button(button,action:act).buttonStyle(ActionStyle(primary:false,height:26))
            SmallButton(icon:"xmark",name:L("不再提示")) { store.dismiss(tip) }
        }.font(.system(size:12.5)).padding(.leading,13).padding(.trailing,6).frame(minHeight:42)
            .background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
    private var icon: String {
        switch tip {
        case .fillPad: "square.grid.3x2"
        case .trace: "questionmark.bubble"
        case .skipTerminal: "macwindow.badge.plus"
        case .tidy: "archivebox"
        }
    }
    private var text: String {
        switch tip {
        case .fillPad(let n): L("遥控器还是空的，帮你挑 %@ 个工具放上去？",String(n))
        case .trace(let n): L("%@ 个工具还没说明来历。可以去本机的 %@ 对话里找，只读取，不上传。",String(n),store.assistants.joined(separator:L("、")))
        case .skipTerminal(let n): L("%@ 个工具可以不弹终端窗口。",String(n))
        case .tidy(let n): L("%@ 个工具可能用不上了，可以收起来。",String(n))
        }
    }
    private var button: String {
        switch tip {
        case .fillPad: L("帮我放好")
        case .trace: L("找一下")
        default: L("看看")
        }
    }
    private func act() {
        switch tip {
        case .fillPad: store.fillPad()
        case .trace: store.requestTracing()
        case .skipTerminal: store.navigate(.modes)
        case .tidy: store.navigate(.cleanup)
        }
    }
}

/// Second half of the first-use check. The tool runs only if the user presses the button here.
struct ReadyStep: View {
    @EnvironmentObject var store: Store
    let id: UUID
    var body: some View {
        if let item = store.data.items.first(where:{ $0.id == id }) {
            VStack(spacing:14) {
                Image(systemName:"checkmark.circle").font(.system(size:42,weight:.light)).foregroundStyle(Color.ink)
                Text(L("「%@」可以用了",item.displayKey)).font(.title2.bold()).multilineTextAlignment(.center)
                Text(L("以后点一下就行。文件内容变化时，会再请你确认一次。"))
                    .foregroundStyle(Color.muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                Button { run(item) } label: {
                    Label(store.offersBoth(item) ? L("启动服务") : store.actionTitle(item),systemImage:store.active(item) ? "arrow.right" : "play.fill").frame(maxWidth:.infinity)
                }.buttonStyle(ActionStyle(height:40)).keyboardShortcut(.defaultAction).padding(.top,6)
                if !store.data.isPinned(item),let destination = store.data.spaces.first(where:{ $0.toolIDs.contains(id) }) {
                    Button(L("前往空间「%@」",destination.name)) { store.sheet = nil; store.switchSpace(destination.id) }
                        .foregroundStyle(Color.link).buttonStyle(.plain)
                }
                HStack(spacing:18) {
                    if !store.data.isPinned(item) {
                        Button(L("放到遥控器")) { store.toggle(item) }
                    } else { Label(L("已在遥控器上"),systemImage:"checkmark").foregroundStyle(Color.muted) }
                    Button(L("以后再说")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                }.buttonStyle(.plain).foregroundStyle(Color.link)
            }.padding(28).sheetWidth(380)
        }
    }
    private func run(_ item: Tool) {
        let place = store.host, both = store.offersBoth(item)
        store.sheet = nil
        DispatchQueue.main.async {
            store.from(place) { if both { store.perform(item) } else { store.remoteAction(item) } }
        }
    }
}

/// A section that stays closed until needed. The whole title row is clickable.
struct Fold<Content: View>: View {
    let title: String
    @State private var open: Bool
    private let content: () -> Content
    init(_ title: String, open: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        _open = State(initialValue:open)
        self.content = content
    }
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Button { withAnimation(.easeOut(duration:0.15)) { open.toggle() } } label: {
                HStack {
                    Text(title).fontWeight(.medium)
                    Spacer()
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.muted)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityValue(open ? L("已展开") : L("已收拢"))
            if open { content() }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct PanelContent: View {
    @EnvironmentObject var store: Store
    let panel: Panel
    @Environment(\.padWidth) private var padWidth
    var body: some View {
        Group {
            switch panel {
            case .projects: ProjectPicker()
            case .maker: MakerPanel()
            case .removal(let plan): RemovalReview(plan:plan)
            case .maintenance: MaintenanceView()
            case .input(let item,let spec): InputSheet(item:item,spec:spec)
            case .source(let item,let path): EditSource(item:item,path:path)
            case .target(let item): TargetReview(item:item)
            case .flow(let item): WorkflowEditor(item:item)
            case .space(let space): SpaceEditor(original:space)
            case .exportKit(let id): ExportKit(single:id)
            case .importKit(let kit): ImportKit(kit:kit)
            case .layout(let layout): ImportLayout(layout:layout)
            case .key(let item): KeyEditor(item:item)
            case .diagnosis(let item,let report,let issue): Diagnosis(item:item,report:report,issue:issue)
            case .fix(let item,let record): HandoffSheet(item:item,record:record)
            case .history: History()
            case .names: NamesPanel()
            case .edit(let item): EditTool(item:item)
            case .review(let tool, let scripts):
                if !tool.trusts(scripts) { FirstUse(item:tool,files:scripts) }
                else { Review(item:tool,files:scripts) }
            }
        }.foregroundStyle(Color.ink).tint(.sea).background(padWidth == nil ? Color.canvas : .clear).preferredColorScheme(.dark)
    }
}
/// Observes the store itself, so a sheet appears even when nothing else on the window changes.
private struct PanelHost: ViewModifier {
    @ObservedObject var store: Store
    func body(content: Content) -> some View {
        content.sheet(item:Binding(get:{ store.host == .library ? store.sheet : nil },
                                   set:{ if $0 == nil && store.host == .library { store.sheet = nil } })) {
            PanelContent(panel:$0).environmentObject(store)
        }
    }
}
extension View {
    func panels(_ store: Store) -> some View { modifier(PanelHost(store:store)) }
    /// The width of a sheet, or of the pad when the same content is shown there.
    func sheetWidth(_ width: CGFloat) -> some View { modifier(SheetWidth(width:width)) }
}
private struct SheetWidth: ViewModifier {
    @Environment(\.padWidth) var pad
    let width: CGFloat
    func body(content: Content) -> some View { content.frame(width:pad ?? width) }
}
private struct PadWidth: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
    var padWidth: CGFloat? { get { self[PadWidth.self] } set { self[PadWidth.self] = newValue } }
}
