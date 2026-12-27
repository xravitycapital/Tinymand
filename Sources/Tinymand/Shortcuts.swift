import AppIntents
import HubCore

/// Actions for the Shortcuts app, Spotlight and Siri. Titles are in Resources/System/<language>.lproj.
/// A tool the user has not confirmed is never run from here. It opens its first look instead.
struct ToolEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name:"工具")
    static let defaultQuery = ToolQuery()
    let id: UUID
    let name: String
    let detail: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title:"\(name)",subtitle:"\(detail)") }
}
struct ToolQuery: EntityStringQuery {
    @MainActor private func all(_ keep: (Tool) -> Bool) async -> [ToolEntity] {
        guard let app = await AppDelegate.ready() else { return [] }
        app.serve()
        let store = app.store
        return store.data.items.filter { !$0.isArchived && keep($0) }.sorted { store.data.isPinned($0) != store.data.isPinned($1) ? store.data.isPinned($0) : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map { ToolEntity(id:$0.id,name:$0.title,detail:store.pending($0) ? L("先确认") : L($0.category)) }
    }
    @MainActor func entities(for ids: [UUID]) async throws -> [ToolEntity] { await all { ids.contains($0.id) } }
    @MainActor func suggestedEntities() async throws -> [ToolEntity] { await all { _ in true } }
    @MainActor func entities(matching text: String) async throws -> [ToolEntity] { await all { $0.matches(text) } }
}
enum ShortcutProblem: Error, CustomLocalizedStringResourceConvertible {
    case missing, unconfirmed
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .missing: "小令里没有这个工具了。"
        case .unconfirmed: "第一次用要先确认。已在小令里打开。"
        }
    }
}
struct RunTool: AppIntent {
    static let title: LocalizedStringResource = "运行工具"
    static let description = IntentDescription("运行一个已经确认过的小令工具。")
    @Parameter(title:"工具") var tool: ToolEntity
    static var parameterSummary: some ParameterSummary { Summary("运行 \(\.$tool)") }
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let app = await AppDelegate.ready() else { throw ShortcutProblem.missing }
        app.serve()
        let store = app.store
        await store.freshState()
        switch store.request(tool.id) {
        case .missing: throw ShortcutProblem.missing
        case .unconfirmed: throw ShortcutProblem.unconfirmed
        case .running(let name): return .result(dialog:"\(name) 已经在运行。")
        case .started(let name): return .result(dialog:"已把 \(name) 交给小令。")
        }
    }
}
extension Store {
    enum Reply: Equatable { case missing, unconfirmed, running(String), started(String) }
    /// The only way a tool runs from outside. The rules are the same as for a press on its key.
    func request(_ id: UUID) -> Reply {
        guard let item = data.items.first(where:{ $0.id == id && !$0.isArchived }) else { return .missing }
        if pending(item) { from(.pad) { openRemote?(); review(item) }; return .unconfirmed }
        if active(item) || busy(item) { return .running(item.title) }
        // A question such as “this file deletes things, continue?” must not hold up Shortcuts.
        DispatchQueue.main.async { [self] in from(.pad) { if item.mode == .form { openRemote?() }; perform(item) } }
        return .started(item.title)
    }
    /// Looks at the running state now and waits for the answer.
    func freshState() async {
        guard refreshEnabled else { return }
        let started = Date()
        if checking { refreshAgain = true } else { check() }
        while (checkedAt ?? .distantPast) < started || checking, Date().timeIntervalSince(started) < 8 { try? await Task.sleep(nanoseconds:50_000_000) }
    }
}
struct OpenPad: AppIntent {
    static let title: LocalizedStringResource = "打开遥控器"
    static let description = IntentDescription("在菜单栏下方打开小令遥控器。")
    @MainActor func perform() async throws -> some IntentResult {
        await AppDelegate.ready()?.follow(.pad)
        return .result()
    }
}
struct RunningTools: AppIntent {
    static let title: LocalizedStringResource = "查看正在运行的工具"
    static let description = IntentDescription("检查一次，并列出正在运行的小令工具。")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
        guard let app = await AppDelegate.ready() else { throw ShortcutProblem.missing }
        app.serve()
        await app.store.freshState()
        let names = app.store.data.items.filter(app.store.active).map(\.title)
        if names.isEmpty { return .result(value:[],dialog:"现在没有工具在运行。") }
        return .result(value:names,dialog:"正在运行：\(names.joined(separator:"、"))")
    }
}
struct TapRowShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:RunTool(),phrases:["用\(.applicationName)运行工具","Run a tool with \(.applicationName)"],shortTitle:"运行工具",systemImageName:"play.fill")
        AppShortcut(intent:OpenPad(),phrases:["打开\(.applicationName)遥控器","Open the \(.applicationName) pad"],shortTitle:"打开遥控器",systemImageName:"square.grid.3x2.fill")
        AppShortcut(intent:RunningTools(),phrases:["\(.applicationName)有什么在运行","What is running in \(.applicationName)"],shortTitle:"正在运行的工具",systemImageName:"waveform.path.ecg")
    }
}
