import SwiftUI
import HubCore

extension ControlIntent {
    var label: String {
        switch self {
        case .startPage: L("启动并打开")
        case .openPage: L("打开")
        case .diagnose: L("查看原因")
        case .start: L("启动服务")
        case .stop: L("关闭服务")
        case .pause: L("暂停服务")
        case .guidance: L("如何关闭")
        case .interrupt: L("停止任务")
        case .wait: L("正在处理…")
        case .run: L("运行")
        }
    }
    var icon: String {
        switch self {
        case .openPage: "safari"
        case .diagnose: "exclamationmark.circle"
        case .start,.run,.startPage: "play.fill"
        case .pause: "pause.fill"
        case .stop,.interrupt: "stop.fill"
        case .guidance: "questionmark.circle"
        case .wait: "hourglass"
        }
    }
}
extension Store {
    func control(_ item: Tool) -> ControlIntent {
        if serviceWaits[item.id] != nil { return .wait }
        if item.isScript && !busy(item), let report = facts[item.id]?.readiness,
           needsRepair(item,report) { return .diagnose }
        if item.localPage != nil { return webIntent(item) }
        let connected = observations[item.id]?.hasEvidence == true || online.contains(item.id)
        let unresolved = item.isService && !connected && (live(item) == .unprobed || live(item) == .unknown)
        let transient = stopping.contains(item.id) || stopChecks[item.id] != nil
            // A start script that keeps running is the service itself, so it can be stopped once it answers.
            || (item.isService && processes[item.id] != nil && item.stopPath != nil && (halting.contains(item.id) || !connected))
            || (item.isService && item.allowPortCheck == true && !probed.contains(item.id) && checking)
        if unresolved && !busy(item) && !transient && item.stopPath != nil && !pending(item) { return .guidance }
        return ControlIntent.resolve(item,active:connected,managed:processes[item.id] != nil || flows[item.id] != nil,
            terminal:terminals[item.id] != nil,stopping:transient)
    }
    func refreshStatus() {
        guard refreshEnabled else { return }
        receive()
        manualRefresh = true
        memory.forget()
        refreshFacts()
        pollTerminals()
        if checking { refreshAgain = true } else { check() }
    }
    func tell(_ text:String, seconds:Double = 5) {
        notice = text
        let generation = UUID()
        noticeToken = generation
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds) { [weak self] in
            if self?.noticeToken == generation { self?.notice = "" }
        }
    }
    /// An action can never turn into a different action between drawing it and
    /// clicking it. In particular an old "Review" button cannot start anything.
    func shouldReview(_ item:Tool,intent:ControlIntent) -> Bool {
        pending(item) && (intent == .start || intent == .run || (item.stopPath != nil && (intent == .stop || intent == .pause)))
    }
    func pressShown(_ rendered: Tool, intent: ControlIntent, reviewOnly: Bool, pad: Bool = false) {
        guard let current = currentRecord(rendered.id), !current.isArchived else { return }
        if reviewOnly {
            guard !busy(current) else { return }
            bring(current)
            review(current)
            return
        }
        guard current == rendered, intent == control(current) else {
            tell(L("状态已变化，请核对当前按钮。"))
            return
        }
        if pad { remoteAction(current) } else { useControl(current) }
    }
    func useControl(_ original: Tool) {
        guard let item = data.items.first(where:{ $0.id == original.id }) else { return }
        switch control(item) {
        case .wait: return
        case .diagnose: diagnose(item)
        case .openPage: requestPage(item)
        case .startPage, .start, .run:
            if pending(item) { bring(item); review(item); return }
            perform(item)
        case .interrupt: cancel(item)
        case .guidance: explainStop(item)
        case .pause,.stop:
            if item.stopPath != nil {
                if pending(item) { bring(item); review(item); return }
                perform(item,action:.stop)
            } else if item.stopIdentity != nil { closeIdentified(item) }
            else { explainStop(item) }
        }
    }
    func explainStop(_ item:Tool) {
        if item.stopPath != nil && !busy(item) {
            show(item)
            alert(item.displayKey,L("无法判断它是否在运行。请在详情中选择启动或关闭。"))
            return
        }
        let isTerminal = item.mode == .terminal || terminals[item.id] != nil
        let box = NSAlert()
        box.messageText = L("如何关闭「%@」",item.displayKey)
        box.informativeText = isTerminal
            ? L("请切换到启动它的终端窗口，按住 Control 再按 C。回来点“刷新状态”确认。")
            : L("请从启动它的程序中退出服务。若有专用关闭脚本，可在编辑里选择“停止脚本”。")
        box.addButton(withTitle:L("知道了"))
        box.addButton(withTitle:isTerminal ? L("打开终端") : L("编辑工具"))
        if ask(box.runModal) == .alertSecondButtonReturn {
            if isTerminal {
                NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app"),configuration:.init())
            } else { present(.edit(item)) }
        }
    }
    func closeIdentified(_ item:Tool) {
        guard !stopping.contains(item.id),online.contains(item.id) else { refreshStatus(); return }
        stopping.insert(item.id)
        Task {
            defer { stopping.remove(item.id) }
            do {
                let service = try await Task.detached { try VerifiedService.inspect(item) }.value
                _ = try service.exitSignal()
                guard data.items.contains(item),online.contains(item.id) else { refreshStatus(); return }
                guard confirm(L("关闭「%@」？",item.displayKey),L("请先保存正在编辑的内容。关闭后，使用这个服务的页面将暂时无法使用。你可以随时再次启动。"),L("关闭服务")) else { return }
                guard data.items.contains(item) else { return }
                try await Task.detached { try service.interrupt(item) }.value
                mark(item,.stop)
                log(Record(tool:item,action:.stop,result:L("已请求关闭")))
                verifyStopped(item)
            } catch {
                let message = L("没有关闭任何程序。无法确认正在运行的就是这个项目，请回到原来的窗口关闭，再刷新状态。")
                log(Record(tool:item,action:.stop,result:L("无法确认服务"),output:message,failed:true))
                alert(item.displayKey,message)
                refreshStatus()
            }
        }
    }
    func verifyStopped(_ item: Tool) {
        guard item.port != nil || item.monitorConfig?.label != nil else {
            tell(item.displayKey + " · " + L("关闭脚本已执行，状态无法确认")); return
        }
        stopChecks[item.id] = Date()
        follow()
        tell(item.displayKey + " · " + L("正在确认是否已关闭…"))
        if checking { refreshAgain = true } else { check() }
    }
    func finishChecks(_ reports:[UUID:Observation]) {
        for (id,started) in stopChecks {
            guard let item = data.items.first(where:{ $0.id == id }) else { stopChecks[id] = nil; continue }
            if let report = reports[id],!report.hasEvidence, [.offline,.waiting,.unloaded].contains(report.live) {
                stopChecks[id] = nil
                if item.localPage != nil { resetWeb(id) }
                let result = item.stopName == "暂停" ? L("已暂停") : L("已关闭")
                log(Record(tool:item,action:.stop,result:result))
                tell(item.displayKey + " · " + result)
            } else if Date().timeIntervalSince(started) > 9 {
                stopChecks[id] = nil
                let message = L("尚未确认关闭，请刷新状态或查看运行历史。")
                log(Record(tool:item,action:.stop,result:message,failed:true))
                tell(item.displayKey + " · " + message,seconds:10)
            }
        }
    }
}
/// The one useful action for a tool right now, written as a verb.
struct LiveAction: View {
    @EnvironmentObject var store: Store
    let id:UUID
    var compact:Bool
    var host:Store.Host
    @State private var hover = false
    init(item:Tool,compact:Bool = false,host:Store.Host = .library) {
        self.id = item.id; self.compact = compact; self.host = host
    }
    var body: some View {
        if let current = store.currentRecord(id) { controlView(current) }
    }
    @ViewBuilder private func controlView(_ item:Tool) -> some View {
        if store.offersBoth(item) {
            HStack(spacing:1) {
                part(item,L("启动"),"play.fill",.ink) { if store.offersBoth(item) { store.perform(item) } }
                part(item,L(item.stopName),item.stopName == "暂停" ? "pause.fill" : "stop.fill",.ink) { if store.offersBoth(item) { store.perform(item,action:.stop) } }
            }
        } else {
            let intent = store.control(item)
            let first = store.shouldReview(item,intent:intent)
            let label = store.actionTitle(item)
            part(item,label,first ? "hand.tap" : intent == .run ? item.runIcon : intent.icon,.ink) { store.pressShown(item,intent:intent,reviewOnly:first) }
                .disabled(intent == .wait)
        }
    }
    private func part(_ item:Tool,_ label: String,_ icon: String,_ tint: Color, act: @escaping () -> Void) -> some View {
        Button { store.from(host,act) } label: {
            HStack(spacing:5) {
                if !compact { Image(systemName:icon).font(.system(size:10)) }
                Text(label).font(.system(size:compact ? 12 : 13,weight:.medium)).lineLimit(1).minimumScaleFactor(0.76)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                .background(Color.white.opacity(hover ? 0.14 : 0.08))
        }.buttonStyle(.plain).foregroundStyle(tint).onHover { hover = $0 }.accessibilityLabel(item.displayKey + " · " + label)
    }
}

/// The first-use check. File names and warnings stay visible, and the source is one press away.
/// Confirming never runs anything. The next step offers a separate button for that.
struct FirstUse: View {
    @EnvironmentObject var store: Store
    let item: Tool
    let files: [Script]
    var returnToFlow:(()->Void)? = nil
    var forSharing = false
    var repair:ScriptRepair?
    @State private var acceptSpace = true
    @State private var expanded = Set<String>()
    @State private var length: CGFloat = 200
    @State var done = false
    var body: some View {
        if done { ReadyStep(id:item.id) } else { check }
    }
    private var effect: String {
        switch item.mode {
        case .terminal: L("运行时会打开一个终端窗口。")
        case .managed: L("在后台运行，不弹窗口。")
        case .form: L("运行时先请你填一个名称。")
        }
    }
    private var check: some View {
        let ready = item.mode == .form ? item.inputPrompt(files) != nil : files.allSatisfy(\.executable)
        let offerForm = returnToFlow == nil && !ready && item.mode != .form && item.inputPrompt(files) != nil
        return VStack(alignment:.leading,spacing:15) {
            HStack(spacing:12) {
                Glyph(item:item,size:40)
                VStack(alignment:.leading,spacing:3) {
                    Text(repair != nil ? L("确认新文件") : (store.changed.contains(item.id) || item.baseline != nil) ? L("重新核对「%@」",item.displayKey) : L("第一次使用「%@」",item.displayKey)).font(.title2.bold()).lineLimit(2)
                    Text(files.count > 1 ? L("下面的文件是你认识的吗？") : L("这个文件是你认识的吗？")).foregroundStyle(Color.muted)
                }
            }
            if item.isImportedCopy {
                Label(store.sourceLabel(item),systemImage:"shippingbox")
                    .font(.callout).foregroundStyle(Color.sea).lineLimit(2).truncationMode(.middle)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    ApprovalNotes(item:item,files:files,acceptSpace:$acceptSpace)
                    ForEach(files) { file in card(file) }
                }.onGeometryChange(for:CGFloat.self,of:\.size.height) { length = $0 }
            }.frame(height:min(length,expanded.isEmpty ? 330 : 380))
            VStack(alignment:.leading,spacing:6) {
                if item.mode == .form,let spec = item.inputPrompt(files) {
                    Text(L("将用 %@ 读取并运行这个文件，不改变文件权限。",spec.interpreter)).foregroundStyle(Color.muted)
                }
                if let prior = item.approvedSignals {
                    let more = Set(files.flatMap(\.risks)).subtracting(prior).sorted().map { L($0) }
                    if !more.isEmpty { Text(L("新增提示：%@",more.joined(separator:" · "))).foregroundStyle(Color.warn) }
                }
                if repair != nil { Text(L("保留原按键、工作空间和历史。确认不会运行脚本。")).foregroundStyle(Color.sea) }
                if let page = item.localPage { Text(page.absoluteString).font(.caption).foregroundStyle(Color.muted).textSelection(.enabled) }
                if let config = item.monitorConfig {
                    Text([config.label,config.httpPath.map { "GET 127.0.0.1:" + String(item.port ?? 0) + $0 }].compactMap{$0}.joined(separator:" · ")).foregroundStyle(Color.muted)
                }
                Text(ready ? effect + L("它能做你自己能做的事，不确定来源就先取消。") : offerForm ? L("这个文件无法直接启动。可改用弹窗输入，无需更改文件权限。") : L("这个文件还没有运行权限。请先核对来源，在终端里设置权限后再来确认。"))
                    .foregroundStyle(Color.muted)
            }.font(.callout).fixedSize(horizontal:false,vertical:true)
            HStack {
                if repair == nil {
                    Text(forSharing ? L("仅在本机确认。返回后仍需勾选源码。") : L("确认不会运行它")).font(.caption).foregroundStyle(Color.muted)
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer()
                Button(L("取消")) { if let returnToFlow { returnToFlow() } else { store.sheet = nil } }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                if let repair {
                    Button(L("确认并保留按键")) { store.commitRepair(repair) }.buttonStyle(ActionStyle()).disabled(!ready)
                } else if offerForm {
                    Button(L("启用弹窗输入")) { store.switchMode(item,to:.form) }.buttonStyle(ActionStyle())
                } else {
                    Button(L("我认识，确认")) { if store.approve(item,files,acceptSpace:acceptSpace) { if let returnToFlow { returnToFlow() } else { done = true } } }.buttonStyle(ActionStyle()).disabled(!ready)
                }
            }
        }.padding(24).sheetWidth(500)
            .onExitCommand { if let returnToFlow { returnToFlow() } else { store.sheet = nil } }
    }
    private func card(_ file: Script) -> some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                if files.count > 1 { Text(file.path == item.path ? L("启动") : L(item.stopName)).foregroundStyle(Color.muted) }
                Text(URL(fileURLWithPath:file.path).lastPathComponent).fontWeight(.semibold).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                Spacer()
                SmallButton(icon:"folder",name:L("在访达中显示")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:file.path)])
                }
            }
            Text(compactPath(URL(fileURLWithPath:file.path).deletingLastPathComponent().path))
                .textSelection(.enabled).font(.caption).foregroundStyle(Color.muted)
            // Before the story, so it is never below the fold.
            if !file.risks.isEmpty {
                Label(L("可能会：%@",file.risks.map { L($0) }.joined(separator:"、")),systemImage:"exclamationmark.triangle")
                    .foregroundStyle(Color.ink).font(.callout)
            }
            let now = repair == nil ? (store.currentRecord(item.id) ?? item) : item
            StoryCard(item:now,path:file.path,clues:Clue.read(file.source),place:Place(file.path),compact:true).padding(.vertical,3)
            let open = expanded.contains(file.path)
            Button { if open { expanded.remove(file.path) } else { expanded.insert(file.path) } } label: {
                HStack(spacing:5) { Image(systemName:open ? "chevron.down" : "chevron.right").font(.system(size:9,weight:.semibold)); Text(L("查看文件内容")) }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Color.muted).font(.callout)
            if open {
                Text(file.source).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true).padding(.vertical,7)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(Color.quiet,in:RoundedRectangle(cornerRadius:9))
    }
}
