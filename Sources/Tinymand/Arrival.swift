import SwiftUI
import HubCore

extension Store {
    /// Personal folders, plus the ones the user chose elsewhere.
    var watchedFolders: [String] {
        let home = watchHome
        if data.watchHomeFolder == false { return data.roots }
        return [home] + data.roots.filter { $0 != home }
    }
    private static let positionKey = "watchedUpTo"
    /// The system reports new files by itself. Nothing is searched again and again.
    func startWatching() {
        guard refreshEnabled else { return }
        watchers = []
        let token = UUID()
        watchToken = token
        let inbox = library.folder.path
        if let watch = FolderWatch([inbox],suffix:".json",delay:0.3,found:{ [weak self] names in
            guard names.contains(where:{ $0.contains("/Inbox/") }) else { return }
            Task { @MainActor in self?.receive() }
        }) { watchers.append(watch) }
        guard data.monitor, !watchedFolders.isEmpty else { return }
        // Continues where the last session stopped, so tools made while Tinymand was closed are noticed as well.
        let last = (UserDefaults.standard.object(forKey:Self.positionKey) as? NSNumber)?.uint64Value
        for ext in (data.shellRoots?.isEmpty == false ? Script.extensions : ["command"]) {
            let roots = ext == "command" ? watchedFolders : (data.shellRoots ?? []).filter { data.roots.contains($0) }
            guard !roots.isEmpty else { continue }
            if let watch = FolderWatch(roots,suffix:"." + ext,skipping:data.watchHomeFolder == false ? [] : Arrivals.skipped(watchHome).filter { excluded in !data.roots.contains(where:{ $0 == excluded || $0.hasPrefix(excluded + "/") }) },since:last,found:{ [weak self] names in
                Task { @MainActor in
                    guard self?.watchToken == token else { return }
                    self?.arrived(names)
                }
            }) { watchers.append(watch) }
        }
    }
    func rememberPosition() {
        guard refreshEnabled, watchers.count > 1, let place = watchers.dropFirst().map(\.position).filter({ $0 > 0 }).min(), place > 0 else { return }
        UserDefaults.standard.set(NSNumber(value:place),forKey:Self.positionKey)
    }
    /// Files that appeared by themselves join the list, unconfirmed. Nothing is run, pinned or renamed.
    func arrived(_ paths: [String]) {
        guard data.monitor else { return }
        let revision = libraryRevision, token = watchToken
        let known = Set(data.items.flatMap(\.files) + data.ignored), roots = watchedFolders
        let fresh = paths.filter { !known.contains($0) && Arrivals.accepts($0,under:roots,shells:data.shellRoots ?? []) }
        guard !fresh.isEmpty else { return }
        // A stop script may be written a little after its start script.
        let folders = Set(fresh.map { ($0 as NSString).deletingLastPathComponent })
        let partners = data.arrived.filter { $0.stopPath == nil && $0.isScript && folders.contains(($0.path as NSString).deletingLastPathComponent) }
        Task {
            let tools = await Task.detached(priority:.utility) {
                var tools = Suggestions.tools(fresh + partners.map(\.path)).filter { !Set($0.files).isDisjoint(with:fresh) }
                let names = DisplayNames.suggestions(tools)
                for i in tools.indices {
                    if let old = partners.first(where:{ $0.path == tools[i].path }) { tools[i].title = old.title; tools[i].category = old.category; tools[i].note = old.note }
                    else if let name = names[tools[i].id] { tools[i].title = name }
                }
                return tools
            }.value
            guard data.monitor, token == watchToken, roots == watchedFolders, revision == libraryRevision else { return }
            // A large batch still appears in the unread list, independently of approval.
            let many = tools.count > 6
            let added = data.welcome(tools).count
            rememberPosition()
            guard save(), added > 0 || !many else { return }
            notifyArrival(added)
            if many { tell(L("新增 %@ 个工具，已自动分类。",String(added)),seconds:8) }
            refreshFacts()
        }
    }
    /// Opens the first look at a new tool. Confirming it there also gives it a key.
    func greet(_ item: Tool) { bring(item); review(item) }
    func dismissArrival(_ item: Tool) { data.settle(item.id); save() }
}

/// “A new tool from your conversation.” One at a time, and it never blocks anything.
struct ArrivalCard: View {
    @EnvironmentObject var store: Store
    let item: Tool
    var others = 0
    var host = Store.Host.pad
    var body: some View {
        Notice(close:L("先不用")) { store.dismissArrival(item) } content: {
            HStack(alignment:.top,spacing:11) {
                Glyph(item:item,size:36)
                VStack(alignment:.leading,spacing:3) {
                    Text(origin).font(.system(size:11.5)).foregroundStyle(Color.muted).lineLimit(1)
                    Text(item.title).font(.system(size:13.5,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                    Text(store.about(item)).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                }.padding(.trailing,18)
            }
            HStack(spacing:14) {
                Button(L("看一眼，放上按键")) { store.from(host) { store.greet(item) } }.buttonStyle(ActionStyle(height:28))
                if others > 0 {
                    Button(L("还有 %@ 个",String(others))) { store.show(); store.navigate(.pending) }.buttonStyle(.plain).font(.system(size:12)).foregroundStyle(Color.link)
                }
            }.padding(.leading,47)
        }
    }
    private var origin: String {
        guard let past = item.background?[item.path], past.found else { return L("新工具") }
        return past.title.isEmpty ? L("新工具 · 来自 %@",past.source) : L("新工具 · 来自 %@「%@」",past.source,past.title)
    }
}
/// A quiet card with a close button in its corner.
struct Notice<Content: View>: View {
    let close: String
    let dismiss: () -> Void
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment:.leading,spacing:10,content:content)
            .frame(maxWidth:.infinity,alignment:.leading).padding(12)
            .background(Color.white.opacity(0.07),in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(alignment:.topTrailing) { SmallButton(icon:"xmark",name:close,tap:dismiss).scaleEffect(0.82).padding(3) }
    }
}
