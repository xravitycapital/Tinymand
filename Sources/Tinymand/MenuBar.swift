import SwiftUI
import HubCore

/// Where the pad hangs. Kept free of AppKit state so it can be tested.
enum PadPlace {
    static let gap: CGFloat = 5
    /// `icon` is nil when the menu-bar item is hidden, for example behind the notch.
    static func frame(_ size: CGSize, icon: CGRect?, visible: CGRect) -> CGRect {
        let top = min(icon?.minY ?? visible.maxY,visible.maxY) - gap
        let height = min(size.height,top - visible.minY - gap)
        let right = visible.maxX - size.width - gap
        let x = max(visible.minX + gap,min(icon?.minX ?? right,right))
        return CGRect(x:x,y:top - height,width:size.width,height:height)
    }
}

final class PadPanel: NSPanel {
    var cancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { cancel?() }
}

/// The menu-bar icon and the pad below it. It opens without taking over the active app,
/// and closes on a click elsewhere, Esc, or a switch to another app.
@MainActor final class Pad: NSObject, NSWindowDelegate, NSDraggingDestination {
    private let store: Store
    private var item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    let panel = PadPanel(contentRect:CGRect(x:0,y:0,width:Remote.width,height:300),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:true)
    private var size = CGSize(width:Remote.width,height:300)
    private var watchers = [Any]()

    init(_ store: Store) {
        self.store = store
        super.init()
        configureIcon()
        panel.title = L("小令")
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named:.darkAqua)
        panel.cancel = { [weak self] in
            guard let self, !self.store.dismissPadStep() else { return }
            self.close()
        }
        let glass = NSVisualEffectView()
        glass.material = .popover; glass.state = .active; glass.blendingMode = .behindWindow
        glass.maskImage = Self.mask(15)
        let view = NSHostingView(rootView:PadRoot(store:store) { [weak self] in self?.fit($0) })
        view.sizingOptions = []
        view.autoresizingMask = [.width,.height]
        glass.addSubview(view)
        panel.contentView = glass
        view.frame = glass.bounds
    }
    private func configureIcon() {
        if let button = item.button {
            button.image = Orbit.mark
            button.setAccessibilityLabel(L("小令"))
            button.toolTip = L("小令")
            button.target = self; button.action = #selector(press)
            button.sendAction(on:[.leftMouseDown,.rightMouseDown])
            // Files can be dropped on the icon, because a click elsewhere closes the pad.
            button.window?.registerForDraggedTypes([.fileURL])
            button.window?.delegate = self
        }
    }
    func repair() {
        close()
        item.button?.window?.delegate = nil
        NSStatusBar.system.removeStatusItem(item)
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        configureIcon()
        mark(!store.data.arrived.isEmpty)
        openWhenReady()
    }
    private(set) var isOpen = false
    @objc private func press() {
        if NSApp.currentEvent?.type == .rightMouseDown { menu() } else { toggle() }
    }
    /// The icon gets its place a moment after launch. The pad waits for it, so it opens in the right spot.
    func openWhenReady(_ tries: Int = 30, then: @escaping () -> Void = {}) {
        if icon != nil || tries == 0 { open(); then(); return }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { [weak self] in self?.openWhenReady(tries-1,then:then) }
    }
    /// A small dot on the icon says that a new tool is waiting.
    func mark(_ news: Bool) {
        item.button?.image = news ? Orbit.news : Orbit.mark
        item.button?.setAccessibilityLabel(news ? L("小令") + " · " + L("有新工具") : L("小令"))
        item.button?.toolTip = news ? L("小令") + " · " + L("有新工具") : L("小令")
    }
    func toggle() { if isOpen { close() } else { open() } }
    func open() {
        if !isOpen {
            isOpen = true
            store.spot = nil
            store.padOpened += 1
            store.look()
            if NSApp.isHidden { NSApp.unhideWithoutActivation() }
            place()
            watch()
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        light(true)
    }
    func close() {
        guard isOpen else { return }
        isOpen = false
        panel.orderOut(nil)
        watchers.forEach { NSEvent.removeMonitor($0) }
        watchers = []
        light(false)
        // Hand the keyboard back when nothing else of ours is on screen.
        if NSApp.isActive, NSApp.modalWindow == nil, !NSApp.windows.contains(where:{ $0.isVisible && $0.styleMask.contains(.titled) }) { NSApp.hide(nil) }
    }
    /// Gives the keyboard back to the pad after an alert or file chooser.
    func regain() { if isOpen { panel.makeKey(); light(true) } }

    private var icon: CGRect? {
        guard let window = item.button?.window, window.occlusionState.contains(.visible) || window.isVisible,
              NSScreen.screens.contains(where:{ $0.frame.intersects(window.frame) }), window.frame.width > 1 else { return nil }
        return window.frame
    }
    private func fit(_ value: CGSize) {
        guard value.height > 1, value != size else { return }
        size = value
        if isOpen { place() }
    }
    private func place() {
        let icon = icon
        let screen = icon.flatMap { spot in NSScreen.screens.first { $0.frame.contains(CGPoint(x:spot.midX,y:spot.midY)) } } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        panel.setFrame(PadPlace.frame(size,icon:icon,visible:screen.visibleFrame),display:true)
        panel.invalidateShadow()
    }
    private func light(_ on: Bool) { DispatchQueue.main.async { [weak self] in self?.item.button?.highlight(on && self?.isOpen == true) } }
    private func watch() {
        // Waits for the button to come up, so a file can still be dragged in from another app.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseUp,.rightMouseDown,.otherMouseDown],handler:{ [weak self] _ in
            MainActor.assumeIsolated { self?.outside() }
        }) { watchers.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching:.leftMouseDown,handler:{ [weak self] event in
            MainActor.assumeIsolated {
                if let self, let window = event.window, window !== self.panel, window.styleMask.contains(.titled), NSApp.modalWindow == nil { self.close() }
            }
            return event
        }) { watchers.append(monitor) }
    }
    private func outside() {
        let point = NSEvent.mouseLocation
        guard NSApp.modalWindow == nil, !panel.frame.contains(point), icon?.contains(point) != true else { return }
        close()
    }
    /// Another app or desktop came forward, for example because a key opened it.
    func away() {
        guard isOpen, NSApp.modalWindow == nil, NSEvent.pressedMouseButtons == 0 else { return }
        close()
    }
    private func menu() {
        close()
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) { let row = menu.addItem(withTitle:title,action:action,keyEquivalent:""); row.target = self }
        add(L("管理中心"),#selector(library))
        add(L("做别的工具"),#selector(createTool))
        add(L("发现 AI 工具"),#selector(projects))
        add(L(store.sweepTask == nil ? "重新扫描" : "停止查找"),#selector(rescan))
        menu.addItem(.separator())
        let heading = L("界面语言")
        let labels = heading.lowercased().contains("language") ? heading : heading + " · Language"
        let row = menu.addItem(withTitle:labels,action:nil,keyEquivalent:"")
        row.image = NSImage(systemSymbolName:"globe",accessibilityDescription:heading)
        let choices = NSMenu()
        for pair in [(code:AppLanguage.system,name:L("跟随系统"))] + AppLanguage.options {
            let language = choices.addItem(withTitle:pair.name,action:#selector(changeLanguage(_:)),keyEquivalent:"")
            language.representedObject = pair.code; language.target = self
            language.state = store.language == pair.code ? .on : .off
            if pair.code == AppLanguage.system { choices.addItem(.separator()) }
        }
        row.submenu = choices
        add(L("设置…"),#selector(settings))
        menu.addItem(.separator())
        add(L("退出小令"),#selector(quit))
        // Attached only while it is open, so a normal click still shows the pad.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }
    @objc private func changeLanguage(_ sender:NSMenuItem) {
        if let code = sender.representedObject as? String { store.selectLanguage(code) }
    }
    @objc private func createTool() { store.makeTool() }
    @objc private func projects() { store.findProjects() }
    @objc private func rescan() {
        if let task = store.sweepTask { task.cancel() }
        else { store.show(); store.scan() }
    }
    @objc private func library() { store.show() }
    @objc private func settings() { store.openSettings?() }
    @objc private func quit() { NSApp.terminate(nil) }

    private static func mask(_ radius: CGFloat) -> NSImage {
        let side = radius*2 + 1
        let image = NSImage(size:CGSize(width:side,height:side),flipped:false) { rect in
            NSColor.black.setFill(); NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill(); return true
        }
        image.capInsets = NSEdgeInsets(top:radius,left:radius,bottom:radius,right:radius)
        image.resizingMode = .stretch
        return image
    }

    // MARK: Files dropped on the icon
    func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { open(); return .copy }
    func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        store.from(.pad) { store.addFiles(urls,toPad:true) }
        return true
    }
}
private struct PadRoot: View {
    @ObservedObject var store: Store
    let fit: (CGSize) -> Void
    var body: some View {
        LanguageRoot(store:store,content:Remote())
            .fixedSize(horizontal:false,vertical:true)
            .onGeometryChange(for:CGSize.self,of:\.size) { fit($0) }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Color.white.opacity(0.13)).allowsHitTesting(false))
            .clipShape(RoundedRectangle(cornerRadius:15))
            .ignoresSafeArea()
    }
}

/// The ordinary windows. Tinymand shows a Dock icon only while one of them is open.
@MainActor final class Windows: NSObject, NSWindowDelegate {
    private let store: Store
    private var open = [String:NSWindow]()
    init(_ store: Store) { self.store = store }
    var isShowing: Bool { open["library"].map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false }
    /// Coming back to a window that was covered shows the current state, not the last one.
    func windowDidChangeOcclusionState(_ notification: Notification) { if isShowing { store.look() } }
    func windowDidBecomeKey(_ notification: Notification) { if isShowing { store.look() } }
    func localizeTitles() {
        open["settings"]?.title = L("设置")
        open["library"]?.title = L("小令 · 管理中心")
    }
    func library() {
        show("library",L("小令 · 管理中心"),CGSize(width:1130,height:730),[.resizable,.miniaturizable,.fullSizeContentView]) {
            Home().frame(minWidth:975,minHeight:630).preferredColorScheme(.dark)
        }
    }
    func settings() {
        show("settings",L("设置"),CGSize(width:500,height:610),[]) { Preferences().preferredColorScheme(.dark) }
    }
    private func show<V: View>(_ id: String, _ title: String, _ size: CGSize, _ style: NSWindow.StyleMask, @ViewBuilder _ content: () -> V) {
        if open[id] == nil {
            let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:style.union([.titled,.closable]),backing:.buffered,defer:false)
            window.identifier = .init(id)
            window.title = title
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named:.darkAqua)
            window.titlebarAppearsTransparent = true
            if style.contains(.fullSizeContentView) { window.titleVisibility = .hidden }
            window.backgroundColor = NSColor(Color.canvas)
            let view = NSHostingView(rootView:LanguageRoot(store:store,content:content()))
            view.sizingOptions = style.contains(.resizable) ? [.minSize] : []
            window.contentView = view
            window.setContentSize(size)
            window.center()
            window.setFrameAutosaveName("TapRow." + id)
            window.delegate = self
            open[id] = window
        }
        NSApp.setActivationPolicy(.regular)
        if open[id]?.isMiniaturized == true { open[id]?.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps:true)
        open[id]?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = window.identifier?.rawValue else { return }
        if id == "library", store.host == .library { store.sheet = nil }
        open[id] = nil
        if open.isEmpty { DispatchQueue.main.async { if self.open.isEmpty && !UserDefaults.standard.bool(forKey:"keepInDock") { NSApp.setActivationPolicy(.accessory) } } }
    }
}
