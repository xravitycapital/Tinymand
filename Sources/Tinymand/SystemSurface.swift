import CoreSpotlight
import Foundation
import HubCore
import WidgetKit

/// What the rest of macOS may see of Tinymand: names for Spotlight, and the first keys for the widget.
/// Paths, conversations and results stay inside the library.
@MainActor final class SystemSurface {
    nonisolated static let spotlightKey = "showInSpotlight"
    private static let domain = "tools"
    private var shelf: Shelf?
    private var listed: [UUID:String]?
    private var waiting = false
    private var clearing = false

    /// Several changes in a row become one update.
    func publish(_ store: Store) {
        guard store.refreshEnabled, !waiting else { return }
        waiting = true
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self, weak store] in
            guard let self, let store else { return }
            self.waiting = false
            self.updateWidget(store); self.updateSpotlight(store)
        }
    }
    private func updateWidget(_ store: Store) {
        let now = Shelf(keys:store.data.pinned.prefix(6).map(Shelf.Key.init),hint:L("在小令里放上常用按键"))
        guard now != shelf else { return }
        let url = store.library.folder.appendingPathComponent(Shelf.file)
        guard let data = try? JSONEncoder().encode(now) else { return }
        if (try? Data(contentsOf:url)) == data { shelf = now; return }
        try? FileManager.default.createDirectory(at:store.library.folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard (try? data.write(to:url,options:.atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        shelf = now
        WidgetCenter.shared.reloadAllTimelines()
    }
    private func updateSpotlight(_ store: Store) {
        guard Bundle.main.bundleIdentifier != nil, CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        if clearing { return }
        guard UserDefaults.standard.object(forKey:Self.spotlightKey) as? Bool ?? true else {
            if listed != [:] { index.deleteSearchableItems(withDomainIdentifiers:[Self.domain]); listed = [:] }
            return
        }
        if listed == nil {
            clearing = true
            index.deleteSearchableItems(withDomainIdentifiers:[Self.domain]) { [weak self,weak store] _ in
                Task { @MainActor in
                    guard let self,let store else { return }
                    self.clearing = false; self.listed = [:]; self.updateSpotlight(store)
                }
            }
            return
        }
        var now = [UUID:String](), changed = [CSSearchableItem]()
        for tool in store.data.items where !tool.isArchived {
            // Exclude notes: they can contain extracted comments, absolute paths or credentials.
            let words = [tool.displayKey,tool.title,L(tool.category)]
            now[tool.id] = words.joined(separator:"\n")
            guard listed?[tool.id] != now[tool.id] else { continue }
            let about = CSSearchableItemAttributeSet(contentType:.text)
            about.title = tool.title; about.displayName = tool.title
            about.contentDescription = L("小令") + " · " + L(tool.category)
            about.keywords = [tool.displayKey,L(tool.category),L("小令")]
            let item = CSSearchableItem(uniqueIdentifier:tool.id.uuidString,domainIdentifier:Self.domain,attributeSet:about)
            item.expirationDate = .distantFuture
            changed.append(item)
        }
        if let old = listed {
            let gone = Set(old.keys).subtracting(now.keys).map(\.uuidString)
            if !gone.isEmpty { index.deleteSearchableItems(withIdentifiers:gone) }
            if !changed.isEmpty { index.indexSearchableItems(changed) }
        }
        listed = now
    }
    static func tool(in activity: NSUserActivity) -> UUID? {
        guard activity.activityType == CSSearchableItemActionType else { return nil }
        return (activity.userInfo?[CSSearchableItemActivityIdentifier] as? String).flatMap(UUID.init)
    }
}
