import SwiftUI
import HubCore
import Carbon.HIToolbox

@MainActor final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var callback: (() -> Void)?
    func register(_ callback: @escaping () -> Void) -> Bool {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let id = EventHotKeyID(signature: 0x594A494E, id: 1)
        self.callback = callback
        guard InstallEventHandler(GetApplicationEventTarget(), { _,evt,ctx in
            guard let ctx, let evt else { return OSStatus(eventNotHandledErr) }
            var value = EventHotKeyID()
            guard GetEventParameter(evt, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &value) == noErr,
                value.signature == 0x594A494E, value.id == 1 else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<HotKey>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { key.callback?() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return false }
        guard RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id,
                                  GetApplicationEventTarget(), 0, &ref) == noErr else { unregister(); return false }
        return true
    }
    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        ref = nil; handler = nil; callback = nil
    }
}
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AppInstance.openStore()
    private var pad: Pad?
    private var windows: Windows?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let pad = Pad(store), windows = Windows(store)
        self.pad = pad; self.windows = windows
        if UserDefaults.standard.bool(forKey:"keepInDock") { NSApp.setActivationPolicy(.regular) }
        store.repairIcon = { pad.repair() }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(showExisting(_:)),name:AppInstance.reopen,object:nil)
        store.openRemote = { pad.open() }
        store.closeRemote = { pad.close() }
        store.toggleRemote = { pad.toggle() }
        store.regainRemote = { pad.regain() }
        store.reopen = { windows.library() }
        store.badge = { pad.mark($0) }
        pad.mark(!store.data.arrived.isEmpty)
        Self.shared = self
        store.languageChanged = { [weak pad, weak windows] in
            pad?.panel.title = L("小令")
            windows?.localizeTitles()
        }
        store.openSettings = { pad.close(); windows.settings() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(switched),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        center.addObserver(self,selector:#selector(switched),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        // Stay quiet when macOS starts Tinymand at login. Otherwise show where it lives.
        let atLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword:keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
            guard let self else { return }
            self.isUp = true
            if let kit = self.incomingKit { self.incomingKit = nil; store.previewKit(kit) }
            else if let wish = self.wish { self.follow(wish) } else if !atLogin && !self.isServing { pad.openWhenReady() }
        }
    }
    /// The running app, for actions that Shortcuts starts.
    static private(set) weak var shared: AppDelegate?
    /// A shortcut may arrive while the app is still starting.
    static func ready() async -> AppDelegate? {
        for _ in 0..<100 where shared == nil { try? await Task.sleep(nanoseconds:50_000_000) }
        return shared
    }
    private var isUp = false
    private var wish: Address?
    private var incomingKit:URL?
    /// Set when macOS started Tinymand only to carry out a shortcut. Nothing is opened then.
    private(set) var isServing = false
    func serve() { if !isUp { isServing = true } }
    /// Shows what a widget, Spotlight or a link asked for. It never runs anything.
    func follow(_ address: Address) {
        guard isUp, let pad else { wish = address; return }
        wish = nil
        var target: UUID?
        if case .tool(let id) = address, let item = store.data.items.first(where:{ $0.id == id }) {
            if item.isArchived { store.show(item); return }
            target = id
        }
        pad.openWhenReady { [store] in store.spot = target }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if let kit = urls.first(where:{ ToolKit.isKitURL($0) }) {
            if isUp { store.previewKit(kit) } else { incomingKit = kit }
            return
        }
        if let address = urls.lazy.compactMap(Address.init).first { follow(address) }
    }
    func application(_ application: NSApplication, continue activity: NSUserActivity, restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard let id = SystemSurface.tool(in:activity) else { return false }
        follow(.tool(id)); return true
    }
    @objc private func showExisting(_ note:Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if store.sheet != nil && store.host == .library { store.show() } else { pad?.open() }
        }
    }
    func applicationWillTerminate(_ notification: Notification) { store.assistantTask?.cancel(); store.rememberPosition() }
    @objc private func switched(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app == .current { return }
        pad?.away()
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !store.processes.isEmpty || !store.flows.isEmpty, !store.confirm(L("仍有脚本在运行"),L("退出后将无法继续跟踪这些进程或获取输出。"),L("仍然退出")) {
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if UserDefaults.standard.bool(forKey:"keepInDock") { store.show() } else { pad?.open() }
        }
        return true
    }
}
@main
struct TinymandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    /// The pad and windows are managed in MenuBar.swift. This scene only carries the menu commands.
    var body: some Scene {
        Settings { EmptyView() }.commands { MenuCommands(store:delegate.store) }
    }
}
struct MenuCommands: Commands {
    @ObservedObject var store: Store
    var body: some Commands {
        CommandGroup(replacing:.newItem) {
            Button(L("添加工具…")) { store.show(); store.pickFiles() }.keyboardShortcut("o")
            Button(L("自动查找指定文件夹…")) { store.show(); store.addFolder() }.keyboardShortcut("o",modifiers:[.command,.shift])
        }
        CommandGroup(replacing:.appSettings) {
            Button(L("设置…")) { store.openSettings?() }.keyboardShortcut(",")
        }
        CommandMenu(L("工具")) {
            Button(L("把几个步骤连起来…")) { store.show(); store.sheet = .flow(Tool.workflow("",steps:[],category:L("工作流"))) }
            Button(L("新建工作空间…")) { store.editWorkspace(nil) }
            Button(L("分享工具包…")) { store.present(.exportKit(nil)) }
            Button(L("导入工具包…")) { store.openKitPicker() }
            Button(L("导入按键布局…")) { store.show(); store.loadFile(manifest:false) }
            Button(L("导出全部按键…")) { store.exportLayout(favorites:false) }
            Divider()
            Button(L("遥控器")) { store.openRemote?() }.keyboardShortcut("1")
            Button(L("管理中心")) { store.show() }.keyboardShortcut("2")
            Button(L("搜索")) { store.show(search:true) }.keyboardShortcut("f")
            Button(L("发现 AI 工具")) { store.findProjects() }.disabled(store.sweepTask != nil || store.working)
            Button(L("自动查找工具")) { store.show(); store.startSweep() }.disabled(store.sweepTask != nil || store.working)
            Button(L("刷新运行状态")) { store.refreshStatus() }.keyboardShortcut("r")
            Button(L("再查一遍指定文件夹")) { store.scan() }.keyboardShortcut("r",modifiers:[.command,.shift])
            Button(L("备份与修复")) { store.present(.maintenance) }
            Button(L("运行历史")) { store.show(); store.sheet = .history }.keyboardShortcut("y")
        }
    }
}
