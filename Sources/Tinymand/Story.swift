import SwiftUI
import HubCore

extension Store {
    /// Scripts whose past has not been looked up yet, or is worth another look.
    var untraced: [Tool] {
        data.items.filter { item in
            item.isScript && item.files.contains { path in !(item.background?[path]?.isCurrent(for:path) ?? false) }
        }
    }
    /// Shown as a hint only before the user has decided, and only if there is something to read.
    var traceable: Int { data.readChats == nil && !assistants.isEmpty ? untraced.filter { !$0.isArchived }.count : 0 }

    @discardableResult func requestTracing() -> Bool {
        if data.readChats == true { return true }
        guard confirm(L("在本机对话里查找工具的来历"),assistants.joined(separator:" · ") + "\n\n" + L("匹配说明"),L("去对话里找找")) else { return false }
        allowTracing()
        return data.readChats == true
    }
    func allowTracing() {
        if data.readChats != true {
            data.readChats = true; data.expandedLookup = true
            guard save() else { data.readChats = false; return }
        }
        trace()
    }
    func forbidTracing() {
        data.readChats = false
        traceToken = UUID()
        traceTask?.cancel(); traceTask = nil; tracing = []
        for i in data.items.indices { data.items[i].background = nil }
        save()
    }
    func traceIfAllowed() {
        guard refreshEnabled, data.readChats == true, !untraced.isEmpty else { return }
        trace(quietly:true)
    }
    func trace(_ only: Tool? = nil, quietly: Bool = false) {
        guard data.readChats == true, traceTask == nil else { return }
        let targets = only.map { [$0] } ?? untraced
        let initial = Set(data.items.map(\.id))
        let subjects = targets.flatMap { item in item.files.compactMap { path -> Subject? in
            if only == nil, item.background?[path]?.isCurrent(for:path) == true { return nil }
            return Subject(path,link:item.origins?[path])
        } }
        guard !subjects.isEmpty else { return }
        tracing = Set(targets.map(\.id))
        let token = UUID(); traceToken = token
        let tracer = tracer
        traceTask = Task { [weak self] in
            let worker = Task.detached(priority:.utility) { tracer.search(subjects) }
            let found = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self else { return }
            guard self.traceToken == token else { return }
            self.traceTask = nil; self.tracing = []
            // Permission may have been withdrawn while the search ran.
            guard self.data.readChats == true, !Task.isCancelled else { return }
            var count = 0
            for i in self.data.items.indices {
                for path in self.data.items[i].files {
                    guard let past = found[path], let subject = subjects.first(where:{ $0.path == path }) else { continue }
                    let link = self.data.items[i].origins?[path].flatMap { $0.isEmpty ? nil : $0 }
                    guard link == subject.link else { continue }
                    self.data.items[i].learn(past,about:path)
                    if past.found && path == self.data.items[i].path { count += 1 }
                }
            }
            if self.refreshEnabled && self.untraced.contains(where:{ !initial.contains($0.id) }) {
                self.traceIfAllowed()
            }
            if !quietly { self.tell(count > 0 ? L("找到了 %@ 个工具的来历。",String(count)) : L("这次没有找到相关对话。"),seconds:8) }
        }
    }
    /// A toolkit's name is local provenance. An older import can instead
    /// use the name of its first surviving workspace as a location hint.
    func importName(_ item:Tool) -> String {
        if let name=item.importedKitName { return name }
        return data.spaces.first { $0.toolIDs.contains(item.id) }?.name ?? L("已导入的工具包")
    }
    private var repeatedNames:Set<String> {
        once("repeatedNames") {
            let names = data.items.filter { !$0.isArchived }.map(\.displayKey)
            return Set(Dictionary(grouping:names,by:{$0}).filter{ $0.value.count > 1 }.keys)
        }
    }
    func sourceBadge(_ item:Tool) -> String? {
        guard repeatedNames.contains(item.displayKey) else { return nil }
        let copies = data.items.filter { !$0.isArchived && $0.displayKey == item.displayKey }
        guard copies.contains(where: \.isImportedCopy) else { return nil }
        let label = item.isImportedCopy ? importName(item) : L("本机文件")
        let same = copies.filter { other in
            other.isImportedCopy == item.isImportedCopy && (!item.isImportedCopy || importName(other) == label)
        }
        if same.count > 1,let index=same.firstIndex(where:{ $0.id == item.id }) { return label + " · " + String(index+1) }
        return label
    }
    func sourceLabel(_ item:Tool) -> String {
        guard item.isImportedCopy else { return item.folderName }
        let name=sourceBadge(item) ?? importName(item)
        return item.importedKitName == nil ? L("已导入 · %@",name) : L("来自工具包 · %@",name)
    }
    func about(_ item: Tool) -> String {
        if item.isImportedCopy { return sourceLabel(item) }
        if !item.note.isEmpty { return item.note }
        if let story = item.story { return story }
        if let clue = facts[item.id]?.clues.first { return clue.text }
        return item.folderName
    }
}
extension Clue {
    var text: String { kind.rawValue.contains("%@") ? L(kind.rawValue,value ?? "") : L(kind.rawValue) }
}
extension Background {
    var headline: String {
        let name = title.isEmpty ? L("未命名对话") : title
        switch evidence {
        case .created: return L("可能来自 %@ 的「%@」",source,name)
        case .changed: return L("可能来自 %@ 的「%@」",source,name)
        case .mentioned, .nearby: return L("可能来自 %@ 的「%@」",source,name)
        case .linked: return L("你关联到 %@ 的「%@」",source,name)
        case .none: return L("没找到做它的对话")
        }
    }
    var basis: String {
        switch evidence {
        case .created: L("依据：对话里有写出这个文件的记录。")
        case .changed: L("依据：对话里改过这个文件，但没找到最初是谁写的。")
        case .mentioned: L("依据：文件出现的那几天，对话里提到过它。不能完全确定。")
        case .nearby: L("依据：文件出现时，这个对话正在同一个文件夹里工作。不能完全确定。")
        case .linked: L("依据：你手动关联的对话，里面没找到写出它的记录。")
        case .none: L("可能是你自己写的，也可能对话已经清理。下面只依据文件本身。")
        }
    }
}

/// Answers “where did this come from, and what does it do”, and always says how sure that is.
struct StoryCard: View {
    @EnvironmentObject var store: Store
    let item: Tool
    let path: String
    let clues: [Clue]
    let place: Place?
    var compact = false
    @State private var copied = false
    var body: some View {
        let past = item.background?[path]
        VStack(alignment:.leading,spacing:compact ? 7 : 10) {
            HStack(alignment:.firstTextBaseline,spacing:7) {
                if compact { Image(systemName:past?.found == true ? "bubble.left.and.bubble.right" : "questionmark.bubble").foregroundStyle(Color.muted) }
                VStack(alignment:.leading,spacing:3) {
                    Text(headline(past)).fontWeight(.semibold).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                    if let past, past.found, let day = past.date {
                        Text(day.formatted(.dateTime.year().month().day().locale(Locale(identifier:LocaleSettings.code)))).font(.system(size:11.5)).foregroundStyle(Color.muted)
                    }
                }
                Spacer(minLength:0)
            }
            if compact {
                if let past, past.found {
                    if let told = past.told { quote(L("助手的说明"),told) }
                    if let ask = past.ask { quote(L("你当时说"),ask) }
                }
                facts
            } else if let past, past.found {
                // The answer first. What it is based on is one press away, or shown at once when it is not certain.
                if let told = past.told { Text(told).lineSpacing(2.5).fixedSize(horizontal:false,vertical:true).textSelection(.enabled) }
                if past.evidence != .created { basis(past) }
                Fold(L("来历详情")) {
                    VStack(alignment:.leading,spacing:10) {
                        if let ask = past.ask { quote(L("你当时说"),ask) }
                        facts
                        if past.evidence == .created { basis(past) }
                        actions(past)
                    }
                }.foregroundStyle(Color.ink)
            } else {
                facts
                if let past { basis(past) }
                actions(past)
            }
        }.font(.system(size:12.5)).frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private var facts: some View {
        if !clues.isEmpty { row(L("脚本会做"),clues.map(\.text).joined(separator:L("、"))) }
        if !compact, let place { row(place.project == nil ? L("所在文件夹") : L("所在项目"),place.project ?? place.folder) }
        if let bringer = place?.bringer { row(L("带来它的应用"),bringer) }
    }
    private func basis(_ past: Background) -> some View {
        Text(past.basis).font(.system(size:11.5)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
    }
    private func headline(_ past: Background?) -> String {
        if let past { return past.headline }
        if let link = item.origins?[path], !link.isEmpty { return L("你关联到 %@ 的「%@」",link.client.rawValue,link.displayName) }
        return store.tracing.contains(item.id) ? L("正在对话里找来历…") : L("还没查过它的来历")
    }
    @ViewBuilder private func actions(_ past: Background?) -> some View {
        let link = item.conversation(path)
        HStack(spacing:14) {
            if store.tracing.contains(item.id) {
                ProgressView().controlSize(.small)
            } else {
                if let url = link?.url {
                    Button(L("打开对话 ↗")) {
                        if !NSWorkspace.shared.open(url) { store.alert(L("无法打开 Codex"),L("可复制对话 ID，再去 Codex 查找。")) }
                    }.foregroundStyle(Color.link)
                }
                if let id = past?.thread ?? link?.thread, !id.isEmpty {
                    Button(copied ? L("已复制") : L("复制对话 ID")) {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(id,forType:.string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline:.now()+1.6) { copied = false }
                    }.foregroundStyle(Color.link).help(id)
                }
                if store.data.readChats != true {
                    if !store.assistants.isEmpty { Button(L("去对话里找找")) { store.requestTracing() }.foregroundStyle(Color.link).help(L("只在这台 Mac 上读取，不上传。")) }
                } else {
                    Button(past == nil ? L("去对话里找找") : L("重新查找")) { store.trace(item) }.foregroundStyle(Color.muted).disabled(!store.tracing.isEmpty)
                }
                if past?.evidence != .created { Button(L("手动关联…")) { store.sheet = .source(item,path) }.foregroundStyle(Color.muted) }
            }
        }.buttonStyle(.plain).font(.system(size:12))
    }
    private func quote(_ label: String, _ text: String) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(label).font(.system(size:11)).foregroundStyle(Color.muted)
            Text(text).lineSpacing(2.5).lineLimit(compact ? 2 : nil).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }
    }
    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:10) {
            Text(label).foregroundStyle(Color.muted).fixedSize()
            Text(value).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }
    }
}
