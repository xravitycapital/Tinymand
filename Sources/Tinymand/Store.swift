import SwiftUI
import class Combine.AnyCancellable
import HubCore
import UniformTypeIdentifiers

enum SectionID: Hashable {
    case all, stars, running, recent, pending, cleanup, shelf, modes, group(String)
    var name: String {
        switch self {
        case .modes: L("运行方式")
        case .cleanup: L("整理建议")
        case .shelf: L("已收起")
        case .all: L("全部工具")
        case .stars: L("常用")
        case .running: L("运行中")
        case .recent: L("最近使用")
        case .pending: L("待确认")
        case .group(let name): L(name)
        }
    }
    /// Numbers appear only where they ask for attention.
    var counts: Bool { [.running,.pending,.cleanup].contains(self) }
    var icon: String {
        switch self {
        case .modes: "slider.horizontal.3"
        case .cleanup: "lightbulb"
        case .shelf: "archivebox"
        case .all: "square.grid.2x2"
        case .stars: "star"
        case .running: "waveform.path.ecg"
        case .recent: "clock"
        case .pending: "tray"
        case .group(let name): Look.symbol(for:name)
        }
    }
}
enum Panel: Identifiable {
    case maintenance, projects, maker
    case removal(RemovalPlan)
    case flow(Tool), target(Tool), layout(HubCore.Layout), input(Tool, NamePrompt)
    case space(Workspace?), exportKit(UUID?), importKit(ToolKit)
    case fix(Tool,HubCore.Record), diagnosis(Tool,Readiness,PageIssue?)
    case review(Tool,[Script]), edit(Tool), key(Tool), source(Tool,String), history, names
    /// Short steps finish inside the pad. Longer ones open in the management window.
    var fitsPad: Bool {
        switch self {
        case .review, .target, .input, .key, .fix, .diagnosis: true
        default: false
        }
    }
    var id: String {
        switch self {
        case .projects: "projects"
        case .maker: "maker"
        case .removal(let plan): "remove-"+plan.id.uuidString
        case .maintenance: "maintenance"
        case .input(let t,_): "input-" + t.id.uuidString
        case .target(let t): "target-" + t.id.uuidString
        case .space(let entry): "space-" + (entry?.id.uuidString ?? "new")
        case .exportKit: "export-kit"
        case .importKit: "import-kit"
        case .diagnosis(let t,_,_): "diagnosis-" + t.id.uuidString
        case .fix(let t,_): "fix-" + t.id.uuidString
        case .flow(let t): "flow-" + t.id.uuidString
        case .layout: "layout"
        case .review(let t,_): "review-" + t.id.uuidString
        case .edit(let t): "edit-" + t.id.uuidString
        case .source(let t,_): "source-" + t.id.uuidString
        case .names: "names"
        case .key(let t): "key-" + t.id.uuidString
        case .history: "history"
        }
    }
}
enum FilterType: String, CaseIterable { case all = "全部", command = "脚本", service = "服务", other = "其他" }

@MainActor
final class Store: ObservableObject {
    @Published var selection=ToolSelection()
    @Published var removalReceipt:RemovalReceipt?
    @Published var data = Catalog() {
        didSet { if oldValue.activeSpace != data.activeSpace {selection.reset()} }
    }
    @Published var maker = MakerDraft()
    lazy var connections=AIConnections(folder:library.folder,system:refreshEnabled)
    var assistantTask:Task<Void,Never>?
    let community = CommunityDelivery()
    @Published var language = LocaleSettings.preference
    var languageChanged: (() -> Void)?
    @Published var loadingKit = false
    @Published var discovery: DiscoveryStatus?
    var sweepTask: Task<Void,Never>?
    var sweepID = UUID()
    @Published var modeFilter: ModeAdvice? {didSet {if oldValue != modeFilter {selection.reset(keepingMode:true)}}}
    var quietCount: Int { data.items.filter { !$0.isArchived && $0.mode == .terminal && [.canRunQuietly,.inputForm].contains(facts[$0.id]?.advice) }.count }
    @Published var order: ToolOrder = .normal
    @Published var facts: [UUID:ToolFacts] = [:]
    var factGeneration = 0
    /// Conversation lookup. Tests replace the tracer, so real records are never read there.
    var tracer: Tracer
    let assistants: [String]
    let projectRoots:AssistantProjects
    var traceTask: Task<Void,Never>?
    var traceToken = UUID()
    @Published var tracing = Set<UUID>()
    @Published var selected: UUID?
    @Published var scope: SectionID = .all {didSet {if oldValue != scope {selection.reset(keepingMode:false)}}}
    @Published var query = "" {didSet {if oldValue != query {selection.reset(keepingMode:true)}}}
    @Published var kind: FilterType = .all {didSet {if oldValue != kind {selection.reset(keepingMode:true)}}}
    /// Panels open where the user is working. Pad actions stay on the pad when they fit.
    enum Host { case pad, library }
    @Published var sheet: Panel? { didSet { if let sheet { host = (onPad || (oldValue != nil && host == .pad)) && sheet.fitsPad ? .pad : .library } } }
    @Published private(set) var host = Host.library
    private var onPad = false
    @Published var dismissedTips = Set(UserDefaults.standard.stringArray(forKey:"dismissedTips") ?? [])
    @Published var working = false
    /// The last thing that happened. It clears itself, unless saving is off and the user has to know.
    @Published var status = "" { didSet {
        guard !status.isEmpty, writable else { return }
        let shown = status
        DispatchQueue.main.asyncAfter(deadline:.now()+6) { [weak self] in if self?.status == shown { self?.status = "" } }
    } }
    var notificationStarts = [UUID:Date]()
    var runStarts = [UUID:(id:UUID,time:Date,stamp:String?)]()
    @Published var completedResult: CompletedResult?
    var outputWriters = [UUID:ResultRun]()
    var ambiguousOutputs = Set<UUID>()
    @Published var pageRequests: [UUID:PageRequest] = [:]
    @Published var pageIssues: [UUID:PageIssue] = [:]
    @Published var webOwners: [UUID:ProcessWitness] = [:]
    var openWebPage:(URL) -> Bool = { NSWorkspace.shared.open($0) }
    @Published var observations: [UUID:Observation] = [:]
    @Published var flows: [UUID:Task<Void,Never>] = [:]
    @Published var serviceWaits: [UUID:UUID] = [:]
    var serviceTimeout:TimeInterval = 60
    @Published var currentStep: [UUID:UUID] = [:]
    @Published var processes: [UUID: Process] = [:]
    /// Tools whose tracked process is their stop script.
    var halting = Set<UUID>()
    /// Tools the user has just interrupted, so the result is not reported as a failure.
    var interrupted = Set<UUID>()
    @Published var online = Set<UUID>()
    @Published var terminals: [UUID:TerminalTask] = [:]
    @Published var probed = Set<UUID>()
    var repairIcon: (() -> Void)?
    var openRemote: (() -> Void)?
    var closeRemote: (() -> Void)?
    var toggleRemote: (() -> Void)?
    var regainRemote: (() -> Void)?
    var openSettings: (() -> Void)?
    /// Changes each time the pad opens, so it starts from the keys again.
    @Published var padOpened = 0
    let reorderToken = UUID().uuidString
    /// One tool the pad shows by itself, because Spotlight or a widget asked for it.
    @Published var spot: UUID?
    /// The last run that went wrong, until it works, is dealt with, or is dismissed.
    @Published var trouble: HubCore.Record?
    /// When the running state was last looked at.
    @Published var checkedAt: Date?
    /// Tells the menu-bar icon whether something new is waiting.
    var badge: ((Bool) -> Void)?
    var watchers = [FolderWatch]()
    var watchToken = UUID()
    let surface = SystemSurface()
    @Published var changed = Set<UUID>()
    @Published var focusRequest = 0
    var wantsSearch = false
    let library: Library
    let refreshEnabled: Bool
    private let runner = ManagedRunner()
    private(set) var writable = true
    var libraryRevision = UUID()
    @Published var manualRefresh = false
    @Published var notice = ""
    @Published var stopping = Set<UUID>()
    @Published var stopChecks: [UUID:Date] = [:]
    var noticeToken = UUID()
    var refreshAgain = false
    var checking = false
    /// Exists only while something is under way. An idle Tinymand has no clock at all.
    private var pulse: Timer?
    private var pulseIsQuick = false
    /// Services that were just started, and how long to wait for them to answer.
    private var starting = [UUID:Date]()
    private var factsAt = Date.distantPast
    /// Lets the background refresh skip files that have not changed. Running never relies on it.
    let memory = FileMemory()
    /// Answers several views need during one update. Emptied whenever anything changes.
    private var answers = [String:Any]()
    private var changes: AnyCancellable?
    private let shortcut = HotKey()
    var reopen: (() -> Void)?

    /// Where new tools are noticed. Tests point it at their own folder.
    let watchHome: String
    init(library: Library = Library(), refreshEnabled:Bool = true, tracer: Tracer? = nil, watchHome: String = NSHomeDirectory()) {
        self.watchHome = watchHome
        self.refreshEnabled = refreshEnabled
        let home = URL(fileURLWithPath:watchHome)
        let env = tracer == nil && refreshEnabled && watchHome == NSHomeDirectory() ? ProcessInfo.processInfo.environment : [:]
        projectRoots = AssistantProjects(home:home,environment:env)
        self.tracer = tracer ?? (refreshEnabled ? Tracer(home:home,environment:env) : Tracer(records:[]))
        // Do not even check the presence of chat databases before permission.
        assistants = tracer?.available ?? Conversation.Client.allCases.map(\.rawValue)
        self.library = library
        changes = objectWillChange.sink { [weak self] _ in self?.answers.removeAll(keepingCapacity:true) }
        let firstLaunch = library.needsInitialDiscovery
        do { data = try library.load() }
        catch {
            writable = false
            status = L("资料库读取失败")
            DispatchQueue.main.async { self.alert(L("无法读取资料库，已暂停保存"),error.localizedDescription + "\n" + compactPath(self.library.catalog.path)) }
            return
        }
        data.initializeCounts()
        let oldAccess = data.readChats == true && data.expandedLookup != true
        if oldAccess { data.readChats = nil }
        if oldAccess || data.items.contains(where:{ $0.background != nil }) {
            for i in data.items.indices { data.items[i].background = nil }
            if refreshEnabled { save() }
        }
        guard refreshEnabled else { return }
        if firstLaunch {
            data.watchHomeFolder = false
            data.monitor = false
            data.needsWelcome = true
            guard save() else { return }
        }
        receive()
        refreshFacts()
        selected = visible.first?.id
        check()
        if data.shortcut { DispatchQueue.main.async { self.setShortcut(true) } }
        startWatching()
        surface.publish(self)
        if !firstLaunch && data.monitor && !data.roots.isEmpty { scan(atLaunch:true) }
    }
    /// The state is looked at when the user opens the pad or the window, asks for it, or has just done something.
    func look() {
        check()
        rememberPosition()
        if Date().timeIntervalSince(factsAt) > 300 { factsAt = Date(); refreshFacts() }
    }
    /// Follows an action to its end, then stops by itself.
    func follow(starting item: Tool? = nil) {
        if let item, item.isService, item.localPage == nil { starting[item.id] = Date().addingTimeInterval(60) }
        guard refreshEnabled else { return }
        let waiting = !pageRequests.isEmpty || !starting.isEmpty || !stopChecks.isEmpty || !stopping.isEmpty || terminals.values.contains { !$0.started }
        guard waiting || !terminals.isEmpty else { return }
        // Something new to confirm does not wait for the slow round.
        if pulse != nil, !waiting || pulseIsQuick { return }
        pulse?.invalidate(); pulseIsQuick = waiting
        // A script that simply keeps running in Terminal only has to be noticed when it ends.
        pulse = Timer.scheduledTimer(withTimeInterval:waiting ? 2 : 15,repeats:false) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
        pulse?.tolerance = waiting ? 0.3 : 5
    }
    private func beat() {
        pulse = nil
        pollTerminals()
        expirePages()
        starting = starting.filter { id,limit in
            guard limit > Date(), let tool = currentRecord(id) else { return false }
            return tool.monitorConfig?.httpPath == nil ? !online.contains(id) : observations[id]?.live != .ready
        }
        if !pageRequests.isEmpty || !starting.isEmpty || !stopChecks.isEmpty || !stopping.isEmpty { check() }
        follow()
    }
    /// Whether anything is being followed. Used by tests.
    var isFollowing: Bool { pulse != nil }
    func once<T>(_ name: String, _ work: () -> T) -> T {
        // Two steps, because an absent answer would otherwise pass for an empty one.
        if let stored = answers[name], let known = stored as? T { return known }
        let value = work()
        answers[name] = value
        return value
    }
    var categories: [String] {
        once("categories") {
            let existing = Set(data.items.filter { !$0.isArchived }.map(\.category))
            return Suggestions.groups.filter(existing.contains) + existing.subtracting(Suggestions.groups).sorted()
        }
    }
    func count(_ scope: SectionID) -> Int {
        once("counts") {
            var result = [SectionID:Int]()
            let sections: [SectionID] = [.all,.stars,.running,.recent,.pending,.modes,.cleanup,.shelf] + categories.map { .group($0) }
            for item in data.items { for section in sections where includes(item,in:section) { result[section,default:0] += 1 } }
            return result
        }[scope] ?? 0
    }
    func lastRecord(_ id: UUID) -> Record? {
        once("last") { Dictionary(data.history.map { ($0.tool,$0) }) { newer,_ in newer } }[id]
    }
    /// Whether a workflow uses this tool as a step.
    func isStep(_ id: UUID) -> Bool { once("steps") { Set(data.items.flatMap { $0.action?.steps ?? [] }) }.contains(id) }
    /// Lazy rows may outlive the snapshot used to build the section. Read the
    /// actual record on every render, even when its stable ID has not changed.
    func currentRecord(_ id: UUID) -> Tool? {
        let index:[UUID:Int] = once("toolIndices") {
            Dictionary(data.items.indices.map { (data.items[$0].id,$0) },uniquingKeysWith:{ a,_ in a })
        }
        if let i = index[id], data.items.indices.contains(i), data.items[i].id == id { return data.items[i] }
        return data.items.first { $0.id == id }
    }
    var visible: [Tool] { once("visible") { listed } }
    /// The full list has a heading per category. Searching, sorting and the other lists have their own order.
    var isGrouped: Bool { scope == .all && order == .normal && query.trimmingCharacters(in:.whitespaces).isEmpty }
    /// Whatever runs comes first, then one group per category. The pad and the management window agree on this.
    func grouped(_ items: [Tool]) -> [(String,[Tool])] {
        let live = items.filter(active), rest = Dictionary(grouping:items.filter { !active($0) },by:\.category)
        return (live.isEmpty ? [] : [(L("正在运行"),live)]) + categories.compactMap { name in rest[name].map { (L(name),$0) } }
    }
    private var listed: [Tool] {
        let here = data.items.filter {
            (!selection.unused || ($0.isScript && data.usage($0).total==0 && !active($0))) &&
            (scope != .modes || modeFilter == nil || (facts[$0.id]?.advice ?? .unknown) == modeFilter) && (includes($0, in: scope) || ($0.isArchived && scope == .all && !query.isEmpty)) && (kind == .all || ($0.isService ? kind == .service : ($0.isScript ? kind == .command : kind == .other)))
        }
        if scope == .stars && order == .normal {
            // Match the remote across pages. Filtering keeps relative order.
            let candidates = query.trimmingCharacters(in:.whitespaces).isEmpty ? here : find(query,in:here).items
            let visibleIDs = Set(candidates.map(\.id))
            return data.pinned.filter { visibleIDs.contains($0.id) }
        }
        if query.trimmingCharacters(in:.whitespaces).isEmpty {
            let sorted = here.sorted(by:sortedBefore)
            return isGrouped ? grouped(sorted).flatMap(\.1) : sorted
        }
        let result = find(query,in:here)
        return result.hint == nil ? result.items.sorted(by:sortedBefore) : result.items
    }
    var current: Tool? { let items = visible; return items.first { $0.id == selected } ?? items.first }
    /// The highlighted row, its accessibility selection and the detail pane
    /// must all resolve against exactly the same filtered collection.
    func rowIsSelected(_ id:UUID) -> Bool { current?.id == id }
    func moveSelection(by direction:Int) {
        let items = visible
        guard let id = current?.id,let index = items.firstIndex(where:{ $0.id == id }) else { return }
        selected = items[min(items.count-1,max(0,index + direction))].id
    }
    func includes(_ tool: Tool, in scope: SectionID) -> Bool {
        if tool.isArchived { return scope == .shelf || (scope == .running && active(tool)) }
        switch scope {
        case .modes: return tool.isScript
        case .cleanup: return suggestion(tool) != nil
        case .shelf: return false
        case .all: return true
        case .stars: return data.isPinned(tool)
        case .running: return active(tool)
        case .pending: return pending(tool)
        case .recent: return usageDate(tool) != nil
        case .group(let name): return tool.category == name
        }
    }
    func pending(_ tool: Tool) -> Bool { tool.approved.isEmpty || changed.contains(tool.id) }
    func active(_ tool: Tool) -> Bool { live(tool).active || online.contains(tool.id) || busy(tool) }
    func navigate(_ section: SectionID) {
        selection.reset()
        scope = section; modeFilter = nil; order = .normal; query = ""; kind = .all; selected = visible.first?.id
    }
    private var libraryWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "library" }
    }
    func show(_ item: Tool? = nil, search: Bool = false) {
        reopen?()
        closeRemote?()
        if let item { navigate(item.isArchived ? .shelf : .all); selected = item.id }
        if search { navigate(.all); wantsSearch = true; focusRequest += 1 }
    }
    func from(_ place: Host, _ work: () -> Void) {
        let before = onPad
        onPad = place == .pad
        defer { onPad = before }
        work()
    }
    /// Shows the place that will hold the next panel, without leaving the pad when the pad asked for it.
    func bring(_ item: Tool? = nil) {
        if onPad, let openRemote { openRemote(); return }
        // Keep the current group when the user is already looking at this tool.
        if let item, visible.contains(where:{ $0.id == item.id }) {
            if libraryWindow?.isKeyWindow != true { show() }
            selected = item.id
            return
        }
        show(item)
    }
    @discardableResult func dismissPadStep() -> Bool {
        guard host == .pad, sheet != nil else { return false }
        sheet = nil
        return true
    }
    func present(_ panel: Panel) {
        if onPad && panel.fitsPad { openRemote?() } else { show() }
        sheet = panel
    }
    func setShortcut(_ value: Bool) {
        shortcut.unregister()
        if value && !shortcut.register({ [weak self] in self?.toggleRemote?() }) {
            alert(L("快捷键已被占用"),L("请释放 ⌃⌥空格 后再试。"))
            data.shortcut = false
        } else { data.shortcut = value }
        save()
    }
    /// The pad does not make Tinymand the active app, so a dialog has to do that before it appears.
    func ask(_ run: () -> NSApplication.ModalResponse) -> NSApplication.ModalResponse {
        NSApplication.shared.activate(ignoringOtherApps:true)
        defer { regainRemote?() }
        return run()
    }
    func alert(_ title: String, _ text: String) {
        let box = NSAlert()
        box.messageText = title; box.informativeText = L(text)
        box.addButton(withTitle:L("好"))
        _ = ask(box.runModal)
    }
    func confirm(_ title: String, _ details: String, _ yes: String) -> Bool {
        let box = NSAlert()
        box.messageText = title; box.informativeText = details; box.alertStyle = .warning
        box.addButton(withTitle:L("取消"))
        box.addButton(withTitle:yes)
        return ask(box.runModal) == .alertSecondButtonReturn
    }
    @discardableResult func save() -> Bool {
        guard writable else { return false }
        do { try library.save(data); badge?(!data.arrived.isEmpty); if refreshEnabled { surface.publish(self) }; return true }
        catch { status = L("保存失败"); alert(L("无法保存资料库"),error.localizedDescription); return false }
    }
    func receive() {
        guard writable else { return }
        do {
            let entries = try library.pending()
            guard !entries.isEmpty else { return }
            let n = data.welcome(entries.map(\.1)).count
            if save() { for url in Set(entries.map(\.0)) { try FileManager.default.removeItem(at:url) } }
            if n > 0 { notifyArrival(n); refreshFacts(); status = L("新增 %@ 个工具", "\(n)") }
        } catch { status = L("暂时收不到助手添加的工具") }
    }
    func scan(atLaunch:Bool = false) {
        guard !working, sweepTask == nil else { return }
        receive()
        let paths = data.roots
        guard !paths.isEmpty else { if !atLaunch { findProjects() }; return }
        startSweep(roots:paths.map { URL(fileURLWithPath:$0) },scoped:true,shells:Set(data.shellRoots ?? []),atLaunch:atLaunch)
    }
    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        panel.prompt = L("在这里查找")
        panel.message = L("选择放工具的文件夹，以后会自动找出里面的 .command。请选具体的项目文件夹。")
        if panel.runModal() == .OK {
            discoverProjects(panel.urls.map { $0.standardizedFileURL.path },watch:true)
        }
    }
    func pickFiles(toPad: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = L("可以选脚本、应用、文档或文件夹。")
        panel.prompt = L("添加")
        if ask(panel.runModal) == .OK { addFiles(panel.urls,toPad:toPad) }
    }
    /// Accepts scripts, applications, documents and folders. Everything still needs a first-use check.
    func addFiles(_ urls: [URL], toPad: Bool = false) {
        if let kit = urls.first(where:{ ToolKit.isKitURL($0) }) {
            guard urls.count == 1 else { alert(L("导入工具包"),L("请一次只选择一个工具包。")); return }
            previewKit(kit); return
        }
        let all = urls.map { $0.standardizedFileURL.path }
        let paths = all.filter {
            let ext = URL(fileURLWithPath:$0).pathExtension.lowercased()
            return Script.extensions.contains(ext) || (ext.isEmpty && (try? Script.read($0)) != nil)
        }
        let targets = all.filter { !paths.contains($0) }.compactMap {
            try? Tool.openTarget($0,kind:$0.lowercased().hasSuffix(".app") ? .application : .document)
        }
        guard !paths.isEmpty || !targets.isEmpty else { alert(L("这个文件暂时加不了"),L("可以添加脚本（.command、.sh）、应用、文档或文件夹。")); return }
        let additions = Suggestions.tools(paths) + targets
        let n = data.insert(additions, manual:true)
        status = n == 0 ? L("这个工具已经在列表里") : L("新增 %@ 个工具", "\(n)")
        let found = data.items.filter { !Set($0.files).isDisjoint(with:all) }
        if toPad, !found.contains(where:\.isArchived) {
            data.pin(found.map(\.id)); save(); refreshFacts()
            if scope == .stars { navigate(.stars) }
            tell(L("已放到遥控器")); return
        }
        save()
        navigate(.all)
        refreshFacts()
        if let existing = found.first {
            if toPad { show(existing) }
            if existing.isArchived { navigate(.shelf) }
            selected = existing.id
        }
    }
    func review(_ tool: Tool) {
        if !tool.isScript { sheet = .target(tool); return }
        do { sheet = .review(tool, try tool.files.map(Script.read)) }
        catch { diagnose(tool) }
    }
    /// Records the check only. Running stays a separate, explicit press.
    @discardableResult func approve(_ tool: Tool, _ scripts: [Script], acceptSpace:Bool = true) -> Bool {
        guard var updated = data.items.first(where:{ $0.id == tool.id }),
              updated.files == tool.files, updated.monitorConfig == tool.monitorConfig, updated.port == tool.port,
              updated.mode == tool.mode, updated.pagePath == tool.pagePath, updated.scriptOpensPage == tool.scriptOpensPage,
              updated.suggestedSpace == tool.suggestedSpace, updated.resultLocation == tool.resultLocation,
              updated.reportsResult == tool.reportsResult, !busy(updated) else {
            alert(L("请重新确认"),L("文件已变更")); return false
        }
        updated.approved = Dictionary(uniqueKeysWithValues: scripts.map { ($0.path,$0.digest) })
        updated.baseline = ReviewBaseline(updated,scripts:scripts)
        updated.approvedSignals = Set(scripts.flatMap(\.risks)).sorted()
        do {
            _ = try Script.verified(updated)
            var draft = data
            guard let index = draft.items.firstIndex(where:{ $0.id == tool.id }) else { return false }
            draft.items[index] = updated
            try draft.placeReviewed(tool.id,acceptSuggestion:acceptSpace)
            guard commitSpaces(draft) else { return false }
            changed.remove(tool.id)
            check()
            if scope == .pending { navigate(.all); selected = updated.id }
            tell(updated.displayKey + " · " + L("已确认，可以使用了"))
            return true
        } catch { alert(L("暂时无法确认"),error.localizedDescription); return false }
    }
    func put(_ item: Tool) {
        guard let i = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[i] = item
        save()
    }
    /// Saves only how a key looks, so nothing needs confirming again.
    func restyle(_ draft: Tool) {
        guard var now = data.items.first(where:{ $0.id == draft.id }) else { return }
        let name = draft.keyTitle?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        now.keyTitle = name.isEmpty ? nil : name
        now.keySymbol = draft.keySymbol; now.keyColor = draft.keyColor
        put(now)
    }
    func toggle(_ item: Tool) {
        let previous = data
        data.togglePinned(item.id)
        if !save() { data = previous; return }
        refreshFacts()
    }
    func edit(_ item: Tool) {
        guard let old = data.items.first(where: { $0.id == item.id }) else { return }
        var updated = item
        if item.mode == .form && (try? item.inputPrompt(item.files.map(Script.read))) == nil {
            alert(L("暂时不能修改"),L("无法确认弹窗输入格式，请保留原方式。")); return
        }
        if old.files != item.files || old.port != item.port || old.mode != item.mode || old.monitorConfig != item.monitorConfig || old.pagePath != item.pagePath || old.scriptOpensPage != item.scriptOpensPage { updated.approved = [:] }
        if old.reportsResult != item.reportsResult || ((old.reportsResult == true || item.reportsResult == true) && old.resultLocation != item.resultLocation) {
            updated.approved = [:]
        }
        if old.files != item.files || old.port != item.port { updated.stopIdentity = nil; updated.approvedSignals = nil }
        if old.title != item.title { updated.formerTitle = old.formerTitle ?? old.title }
        if !updated.canBeStep, let owner = data.items.first(where:{ $0.action?.steps.contains(updated.id) == true }) {
            alert(L("工作流正在引用此项"),owner.title); return
        }
        if let conflict = data.items.first(where: { $0.id != item.id && !Set(item.files).isDisjoint(with: $0.files) }) {
            guard conflict.isScript && !data.items.contains(where: { $0.action?.steps.contains(conflict.id) == true }) && item.stopPath == conflict.path && conflict.stopPath == nil && item.path != conflict.path &&
                    !busy(conflict) && !data.items.contains(where: { $0.id != item.id && $0.files.contains(item.path) }) else {
                alert(L("路径已被使用"),conflict.title); return
            }
            guard confirm(L("合并「%@」？", "\(conflict.title)"),L("此条目会合并为停止脚本，原文件不动。历史记录一并迁移。"),L("合并")) else { return }
            if let link = conflict.origins?[conflict.path] { updated.link(link,to:conflict.path) }
            let prior = data.usage(conflict)
            data.counts?[item.id.uuidString,default:Usage()].merge(prior)
            data.counts?[conflict.id.uuidString] = nil
            data.replaceReference(conflict.id,with:item.id)
            data.items.removeAll { $0.id == conflict.id }
            for i in data.history.indices where data.history[i].tool == conflict.id { data.history[i].tool = item.id }
        }
        updated.origins = updated.origins?.filter { updated.files.contains($0.key) }
        // A lookup may have finished while the editor was open.
        updated.background = old.background?.filter { updated.files.contains($0.key) }
        if old.port != item.port || old.monitorConfig != item.monitorConfig || updated.approved.isEmpty { updated.allowPortCheck = nil }
        resetWeb(item.id)
        if completedResult?.run.id == item.id { completedResult = nil }
        observations[item.id] = nil
        probed.remove(item.id); online.remove(item.id)
        put(updated); sheet = nil; navigate(item.isArchived ? .shelf : .all); selected = item.id; refreshFacts()
        check()
    }
    func remove(_ tool:Tool) {requestRemoval([tool])}
    func check() {
        guard refreshEnabled, !checking else { return }
        let catalog = data, memory = memory
        let revision = libraryRevision
        let snapshot = catalog.items.filter { !$0.approved.isEmpty || ($0.isService && $0.allowPortCheck == true) }
        let requests = pageRequests.mapValues(\.token)
        let owners = webOwners
        var witnesses = [UUID:ProcessWitness]()
        for item in snapshot where item.localPage != nil && !halting.contains(item.id) {
            if let process = processes[item.id], process.isRunning { witnesses[item.id] = ProcessWitness(process.processIdentifier) }
            else { witnesses[item.id] = terminals[item.id]?.witness }
        }
        let roots = witnesses
        checking = true
        Task {
            let (bad,results) = await Task.detached(priority:.utility) {
                var bad = Set<UUID>(), reports = [UUID:WebProbe]()
                for item in snapshot where !item.approved.isEmpty {
                    do {
                        if item.isScript { if !memory.isTrusted(item) { bad.insert(item.id) } }
                        else if try catalog.reviewToken(for:item) != item.approved[item.path] { bad.insert(item.id) }
                    } catch { bad.insert(item.id) }
                }
                await withTaskGroup(of:(UUID,WebProbe).self) { group in
                    var inFlight = 0
                    for item in snapshot where item.isService && (item.allowPortCheck == true || !bad.contains(item.id)) {
                        if group.isCancelled { break }
                        if inFlight >= 4, let (id,report) = await group.next() {
                            reports[id] = report
                            inFlight -= 1
                        }
                        inFlight += 1
                        let untrusted = bad.contains(item.id)
                        group.addTask {
                            if item.localPage != nil {
                                guard !item.approved.isEmpty, !untrusted else {
                                    let info = await ServiceMonitor().inspect(port:item.port,monitor:nil)
                                    return (item.id,WebProbe(report:info,owner:nil))
                                }
                                let probe = await WebProbe.inspect(item,root:roots[item.id],previous:owners[item.id])
                                return (item.id,probe)
                            }
                            let info = await ServiceMonitor().inspect(port:item.port,monitor:item.monitorConfig)
                            return (item.id,WebProbe(report:info,owner:nil))
                        }
                    }
                    for await (id,info) in group { reports[id] = info }
                }
                return (bad,reports)
            }.value
            guard revision == libraryRevision else { checking = false; check(); return }
            let valid = Set(data.items.filter { snapshot.contains($0) }.map(\.id))
            let accepted = results.filter { valid.contains($0.key) && requests[$0.key] == pageRequests[$0.key]?.token }
            let current = accepted.mapValues(\.report)
            let up = Set(current.filter { $0.value.hasEvidence }.keys)
            if observations != current { observations = current }
            if probed != Set(current.keys) { probed = Set(current.keys) }
            if changed != bad.intersection(valid) { changed = bad.intersection(valid); refreshFacts() }
            if online != up { online = up }
            for id in changed where pageRequests[id] != nil || webOwners[id] != nil { resetWeb(id) }
            for (id,probe) in accepted {
                if let item = currentRecord(id), item.localPage != nil {
                    acceptWebProbe(item,probe,token:requests[id])
                }
            }
            checking = false
            checkedAt = Date()
            if refreshAgain {
                refreshAgain = false
                check()
            } else {
                if manualRefresh {
                    manualRefresh = false
                    tell(L("状态已刷新") + "  " + Date().formatted(.dateTime.hour().minute().second()),seconds:3)
                }
                finishChecks(current)
            }
        }
    }
}
@MainActor func scriptPanel() -> NSOpenPanel {
    let panel = NSOpenPanel()
    panel.message = L("支持 .command、.sh、.zsh、.bash 和带解释器声明的无扩展名 Shell 文件。")
    panel.prompt = L("选择脚本")
    return panel
}

extension Store {
    func perform(_ tool: Tool, action: Action = .start, input:String? = nil, trial:Bool = false) {
        guard let item = data.items.first(where: { $0.id == tool.id }), !busy(item) else { return }
        guard !item.isArchived else { show(item); return }
        if item.isScript && checkBeforeRun(item) { return }
        guard !pending(item) else { bring(item); review(item); return }
        if !item.isScript { startAction(item); return }
        do {
            let scripts = try Script.verified(item)
            guard let target = scripts.first(where: { $0.path == (action == .start ? item.path : item.stopPath) }) else { return }
            if item.mode == .form && input == nil {
                guard let spec = item.inputPrompt(scripts) else { throw Issue("无法确认弹窗输入格式，请保留原方式。") }
                bring(item); sheet = .input(item,spec); return
            }
            if trial {
                guard item.mayTryBackground(scripts),!active(item) else { throw Issue("暂时不能试运行") }
                let warnings = target.risks.map { L($0) }.joined(separator:" · ")
                let details = [L("这会真实执行一次脚本，可能修改文件。不会改变默认方式，失败也不会自动重跑。"),target.path,warnings].filter { !$0.isEmpty }.joined(separator:"\n\n")
                guard confirm(L("后台试运行一次") + " · " + item.title,details,L("确认试运行")) else { return }
            }
            let web = item.localPage != nil
            let occupied = !web && action == .start && item.port.map { LocalPort().check(port:$0) } == true
            if action == .stop {
                let pause = item.stopName == "暂停"
                let summary = pause ? L("暂停后，正在使用它的工具会暂时无法连接。请等待确认结果后再进行其他操作。") : L("请先保存正在编辑的内容。关闭后，使用这个服务的页面将暂时无法使用。你可以随时再次启动。")
                let warnings = target.risks.map { L($0) }.joined(separator:" · ")
                guard confirm(pause ? L("暂停「%@」？",item.displayKey) : L("关闭「%@」？",item.displayKey),
                              summary + "\n\n" + compactPath(target.path) + "\n" + warnings,
                              pause ? L("暂停服务") : L("关闭服务")) else { return }
            } else if !trial && (!target.risks.isEmpty || occupied) {
                let text = [target.path, target.risks.map { L($0) }.joined(separator:" · "),
                            occupied ? L("本地端口已有监听者，可能重复启动。") : ""].filter { !$0.isEmpty }.joined(separator:"\n\n")
                guard confirm(L("确认运行「%@」？", "\(item.title)"),text,L("继续执行")) else { return }
            }
            guard data.items.contains(item), !busy(item) else { return }
            if web {
                if action == .stop {
                    guard let owner = webOwners[item.id], let port = item.port,
                          ProcessWitness.listener(port:port) == owner else { failPage(item,.unknownOwner); return }
                } else if !canStartPage(item) { return }
            }
            let resultRun = action == .start && !trial ? beginResult(item) : nil
            var handedOff = false
            defer { if !handedOff { endResult(resultRun) } }
            if item.mode == .terminal && !trial {
                try openTerminal(item, action, resultRun:resultRun)
                handedOff = true
                if action == .start { trackPageStart(item,script:target) }
            } else {
                if action == .stop { halting.insert(item.id) }
                defer { if processes[item.id] == nil { halting.remove(item.id) } }
                processes[item.id] = try runner.start(item,action:action,input:input,result:resultRun?.channel) { outcome in
                    Task { @MainActor in
                        self.halting.remove(item.id)
                        let cancelled = self.interrupted.remove(item.id) != nil
                        let succeeded = !cancelled && outcome.status == 0 && !outcome.signaled
                        let file = self.finishResult(resultRun,success:succeeded)
                        if web && action == .start && !succeeded { self.pageRequests[item.id] = nil }
                        if cancelled {
                            self.processes[item.id] = nil
                            self.log(Record(tool:item,action:action,result:"已取消",output:outcome.output))
                            if item.isService && item.port != nil { self.verifyStopped(item) }
                            else { self.tell(item.displayKey + " · " + L("已取消")); self.check() }
                            return
                        }
                        self.processes[item.id] = nil
                        let message = outcome.signaled ? L("信号 %@", "\(outcome.status)") : outcome.status == 0 ? "执行成功" : L("退出码 %@", "\(outcome.status)")
                        self.log(Record(tool:item,action:action,result:message,output:outcome.output,failed:!succeeded),file:file)
                        if trial {
                            self.finishTrial(item,success:outcome.status == 0 && !outcome.signaled)
                            return
                        }
                        if item.mode == .form {
                            if outcome.status == 0 { self.tell(item.displayKey + " · " + L("执行成功")) }
                            else { self.alert(L("未完成"),L("请检查名称是否已存在，或原文件夹能否访问。没有自动重试。")) }
                            return
                        }
                        if action == .stop && outcome.status == 0 { self.verifyStopped(item) }
                        else {
                            if outcome.status != 0 {
                                self.tell(item.displayKey + " · " + L("操作未完成，请查看运行历史。"),seconds:8)
                                if action == .stop { self.alert(item.displayKey,String(outcome.output.suffix(600)).isEmpty ? L("操作未完成，请查看运行历史。") : String(outcome.output.suffix(600))) }
                            }
                            self.check()
                        }
                    }
                }
                handedOff = true
                mark(item,action,trial:trial)
                if trouble?.tool == item.id { trouble = nil }
                if action == .start {
                    if !trial { trackPageStart(item,script:target) }
                    follow(starting:item)
                }
                status = L("正在执行 · ") + item.title
                if trial { tell(L("正在试运行，可点“停止任务”中断。")) }
            }
        } catch {
            if (try? Script.verified(item)) == nil { changed.insert(item.id) }
            log(Record(tool:item,action:action,result:"未能执行",output:error.localizedDescription,failed:true))
            alert("未能执行",error.localizedDescription)
        }
    }
    func log(_ entry: Record, file:RunFile? = nil) {
        var record = entry
        if entry.action == .start {
            if let launch = runStarts[entry.tool] {
                record.id = launch.id
                record.startedAt = launch.time
                if record.outcome == .success { record.testStamp = launch.stamp }
                if entry.result != "已交给终端" { runStarts[entry.tool] = nil }
            }
            if record.outcome == .success { record.runFile = file }
        }
        notifyIfNeeded(record)
        data.record(record)
        if fixable(record) {
            trouble = record
            completedResult = nil
        } else if trouble?.tool == record.tool { trouble = nil }
        status = L(record.result) + " · " + record.title
        save()
    }
    func cancel(_ item: Tool) {
        if let flow = flows[item.id] {
            guard confirm(L("取消剩余步骤？"),item.title,L("中断")) else { return }
            flow.cancel()
            if let id = currentStep[item.id],currentRecord(id)?.isService == false,let child = processes[id],child.isRunning { child.terminate() }
            return
        }
        guard let child = processes[item.id], child.isRunning,
              confirm(L("中断「%@」？", "\(item.title)"),L("只向小令启动的当前进程发送终止信号，子进程和独立服务可能继续运行。"),L("中断")) else { return }
        interrupt(item)
    }
    /// Ends only the process Tinymand started itself.
    func interrupt(_ item: Tool) {
        guard let child = processes[item.id], child.isRunning else { return }
        pageRequests[item.id] = nil
        interrupted.insert(item.id)
        child.terminate()
    }
}
