import SwiftUI
import HubCore

extension Store {
    func findProjects() {
        guard !working, sweepTask == nil else { return }
        present(.projects)
    }

    /// A one-time selection must not change the monitoring scope. When adding
    /// watchers, never silently re-enable an old, disabled set of locations.
    func discoverProjects(_ selected:[String], watch:Bool, includeShell:Bool = false, targets:[String] = []) {
        guard !working, sweepTask == nil, !selected.isEmpty || (!targets.isEmpty && data.readChats == true) else { return }
        var draft = data
        if draft.needsWelcome == true {
            draft.needsWelcome = nil
            draft.monitor = false; draft.watchHomeFolder = false
        }
        if watch && !selected.isEmpty {
            if !draft.monitor {
                draft.pausedRoots = Array(Set((draft.pausedRoots ?? []) + draft.roots)).sorted()
                draft.roots = []; draft.watchHomeFolder = false
            }
            draft.pausedRoots?.removeAll { selected.contains($0) }
            draft.monitor = true
            for path in selected where !draft.roots.contains(path) { draft.roots.append(path) }
            draft.shellRoots?.removeAll { selected.contains($0) }
            if includeShell { draft.shellRoots = Array(Set((draft.shellRoots ?? []) + selected)).sorted() }
        }
        guard commitSpaces(draft) else { return }
        startWatching()
        sheet = nil
        navigate(.all)
        startSweep(roots:selected.map { URL(fileURLWithPath:$0) }, targets:data.readChats == true ? targets : [], scoped:true,shells:includeShell ? Set(selected) : [])
    }
}

struct ProjectPicker:View {
    @EnvironmentObject var store:Store
    @State private var folders = [AssistantProjects.Folder]()
    @State private var selected = Set<String>()
    @State private var leads:AssistantProjects.Leads?
    @State private var checking = false
    @State private var lookup: Task<Void,Never>?
    @State private var pickedFiles = Set<String>()
    @State private var watch = false
    @State private var includeShell = false
    private var extra:[AssistantProjects.Folder] {
        let known = Set(folders.map(\.path))
        return (leads?.projects ?? []).filter { !known.contains($0.path) }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label(L("发现 AI 工具"),systemImage:"sparkles").font(.title2.bold())
                Spacer()
                Button(L("添加文件夹…")) { choose() }
            }
            Text(L("找到后先核对文件，确认不会运行它。")).foregroundStyle(Color.muted)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:9) {
                    if folders.isEmpty {
                        Text("Codex · Claude Code · DeepSeek Harness · Cursor · OpenCode").foregroundStyle(Color.muted)
                        Text(L("选择项目文件夹")).font(.headline)
                    }
                    ForEach(folders) { row($0) }
                    Divider().padding(.vertical,4)
                    Toggle(L("在本机对话里查找工具的来历"),isOn:Binding(get:{ store.data.readChats == true },set:{ enabled in
                        if enabled { if store.requestTracing() { search() } }
                        else { clear(); store.forbidTracing() }
                    }))
                    Text(L("匹配说明")).font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                    if store.data.readChats == true {
                        HStack {
                            if checking {
                                ProgressView().controlSize(.small)
                                Button(L("停止查找")) { clear() }
                            } else {
                                Button(L(leads == nil ? "去对话里找找" : "重新查找")) { search() }
                            }
                            if let leads, leads.incomplete { Text(L(" · 文件太多，没有找完")).foregroundStyle(Color.muted) }
                        }
                        if let leads {
                            if extra.isEmpty && leads.targets.isEmpty { Text(L("这次没有找到相关对话。")).foregroundStyle(Color.muted) }
                            ForEach(extra) { row($0) }
                            if !leads.targets.isEmpty {
                                DisclosureGroup(L("记录中的文件") + " · " + String(leads.targets.count)) {
                                    ForEach(leads.targets,id:\.self) { path in
                                        Toggle(isOn:choice(path,in:$pickedFiles)) { filePath(path) }
                                    }
                                }
                            }
                        }
                    }
                }.padding(12)
            }.frame(height:280).background(Color.hoverFill.opacity(0.45),in:RoundedRectangle(cornerRadius:10))
            HStack {
                Text(verbatim:".command").font(.body.monospaced())
                Toggle("+ .sh  ·  .zsh  ·  .bash",isOn:$includeShell).disabled(selected.isEmpty)
            }
            Toggle(L("持续监控所选文件夹"),isOn:$watch).disabled(selected.isEmpty)
            Text(watch && !selected.isEmpty ? L("只在所选文件夹查找，以后有新脚本时提醒。可在设置中关闭。") : L("仅扫描一次"))
                .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(L("取消")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(watch && !selected.isEmpty ? L("在这里查找") : L("仅扫描一次")) {
                    store.discoverProjects(selected.sorted(),watch:watch,includeShell:includeShell,targets:pickedFiles.sorted())
                }.buttonStyle(ActionStyle()).disabled(checking || (selected.isEmpty && pickedFiles.isEmpty))
            }
        }.toggleStyle(.checkbox).padding(22).frame(width:590)
        .onAppear {
            folders = store.projectRoots.common
            for path in store.data.roots + (store.data.pausedRoots ?? []) where !folders.contains(where:{ $0.path == path }) {
                folders.append(.init(L("所在项目"),path))
            }
        }
        .onChange(of:store.data.readChats) { _,enabled in if enabled != true { clear() } }
        .onDisappear { clear() }
    }
    private func choice(_ key:String,in set:Binding<Set<String>>) -> Binding<Bool> {
        Binding(get:{ set.wrappedValue.contains(key) },set:{ if $0 { set.wrappedValue.insert(key) } else { set.wrappedValue.remove(key) } })
    }
    private func row(_ folder:AssistantProjects.Folder) -> some View {
        Toggle(isOn:choice(folder.path,in:$selected)) {
            VStack(alignment:.leading,spacing:2) {
                Text(folder.client).fontWeight(.semibold)
                filePath(folder.path)
            }
        }
    }
    private func filePath(_ path:String) -> some View {
        Text(verbatim:compactPath(path)).font(.system(size:12,design:.monospaced)).foregroundStyle(Color.muted)
            .environment(\.layoutDirection,.leftToRight).fixedSize(horizontal:false,vertical:true).help(path)
    }
    private func choose() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true; picker.canChooseFiles = false; picker.allowsMultipleSelection = true
        picker.prompt = L("选择项目文件夹")
        if store.ask(picker.runModal) == .OK {
            for url in picker.urls {
                let path = url.standardizedFileURL.path
                if !folders.contains(where:{ $0.path == path }) { folders.append(.init(L("所在项目"),path)) }
                selected.insert(path)
            }
        }
    }
    private func clear() {
        lookup?.cancel(); lookup = nil; checking = false
        selected.subtract(extra.map(\.path))
        leads = nil; pickedFiles = []
    }
    private func search() {
        guard store.data.readChats == true else { return }
        clear(); checking = true
        let roots = store.projectRoots
        lookup = Task {
            let worker = Task.detached(priority:.utility) { roots.leads() }
            let found = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, store.data.readChats == true else { return }
            checking = false; leads = found
        }
    }
}
