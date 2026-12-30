import SwiftUI
import HubCore

struct DiscoveryStatus {
    var running = true
    var directories = 0
    var discovered = 0
    var added = 0
    var placed = 0
    var skipped = 0
    var stopped = false
    var skippedPaths = [String]()
    var limited = false
}

extension Store {
    /// `roots` limits the search to given folders. Tests use it so the real disk is never read.
    func startSweep(roots:[URL]? = nil, targets:[String] = [], scoped:Bool = false, shells:Set<String> = [], atLaunch:Bool = false) {
        guard refreshEnabled || roots != nil, sweepTask == nil, !working else { return }
        let blocked = Set(data.ignored + data.items.flatMap(\.files))
        let fresh = data.items.isEmpty && !atLaunch && !scoped
        let revision = libraryRevision
        let scope = data.roots
        let generation = UUID()
        sweepID = generation
        discovery = DiscoveryStatus()
        sweepTask = Task { [weak self] in
            let worker = Task.detached(priority:.utility) { [weak self] in
                var report = DiskSweep().discover(roots:roots ?? DiskSweep.localRoots(),excluding:blocked,scoped:scoped,shells:shells,progress: { [weak self] folders,paths in
                    Task { @MainActor in
                        guard let self,self.sweepID == generation,self.discovery?.running == true else { return }
                        self.discovery?.directories = folders
                        self.discovery?.discovered = paths
                    }
                })
                var seen = Set(report.paths).union(blocked)
                for path in targets where !Task.isCancelled && seen.insert(path).inserted {
                    guard report.paths.count < 500 else { report.limited = true; break }
                    if DiskSweep.exactTarget(path) { report.paths.append(path) }
                    else { report.unreadable += 1; if report.skippedPaths.count < 20 { report.skippedPaths.append(path) } }
                }
                var tools = Task.isCancelled ? [] : Suggestions.tools(report.paths)
                let names = DisplayNames.suggestions(tools)
                for i in tools.indices {
                    if let name = names[tools[i].id] { tools[i].title = name }
                }
                var starter = [UUID]()
                if fresh {
                    var draft = Catalog()
                    draft.insert(tools)
                    starter = Starter.pick(draft,facts:ToolFacts.collect(tools))
                }
                return (report,tools,starter)
            }
            let (report,tools,starter) = await withTaskCancellationHandler {
                await worker.value
            } onCancel: { worker.cancel() }
            guard let self else { return }
            guard revision == self.libraryRevision, !Task.isCancelled, !report.stopped,
                  targets.isEmpty || self.data.readChats == true, !scoped || scope == self.data.roots,
                  !atLaunch || self.data.monitor else {
                self.sweepTask = nil; self.discovery = DiscoveryStatus(running:false,stopped:true); return
            }
            let old = self.data
            // A file event may have arrived during the scan. Never overwrite a newer registration.
            let blockedNow = Set(self.data.ignored + self.data.items.flatMap(\.files))
            let unique = tools.filter { blockedNow.isDisjoint(with:$0.files) }
            let n = scoped ? self.data.welcome(unique).count : self.data.insert(unique)
            let placed = self.data.currentSpace == nil && self.data.pinned.isEmpty ? self.data.pin(starter) : 0
            if n > 0 {
                guard self.save() else { self.data = old; self.sweepTask = nil; self.discovery = nil; return }
                self.refreshFacts()
                if atLaunch { self.notifyArrival(n) }
            }
            self.discovery = DiscoveryStatus(running:false,directories:report.folders,discovered:report.paths.count,
                added:n,placed:placed,skipped:report.unreadable,stopped:false,skippedPaths:report.skippedPaths,limited:report.limited)
            if atLaunch && n == 0 && report.unreadable == 0 && !report.limited { self.discovery = nil }
            self.sweepTask = nil
            self.status = L("新增 %@ 个工具",String(n))
        }
    }
}

struct DiscoveryBanner: View {
    @EnvironmentObject var store:Store
    var compact = false
    var body: some View {
        if let result = store.discovery {
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    if result.running { ProgressView().controlSize(.small) }
                    else { Image(systemName:result.stopped ? "pause.circle" : "checkmark.circle").foregroundStyle(Color.muted) }
                    Text(result.running ? L("正在帮你找工具") : result.stopped ? L("查找已停止") : L("查找完成"))
                        .font(.headline)
                    Spacer()
                    if result.running {
                        Button(L("停止查找")) { store.sweepTask?.cancel() }
                    } else {
                        if result.added > 0 {
                            Button(L("查看工具")) { store.show(); store.navigate(.all); store.discovery = nil }
                                .buttonStyle(.plain).foregroundStyle(Color.link)
                        } else {
                            Button(L("手动添加")) { store.show(); store.pickFiles() }
                        }
                        SmallButton(icon:"xmark",name:L("关闭提示")) { store.discovery = nil }
                    }
                }
                if result.running {
                    Text(L("看了 %@ 个文件夹，找到 %@ 个",String(result.directories),String(result.discovered)))
                    Text(L("只看本机文件，不会运行它们。")).foregroundStyle(Color.muted)
                } else if !result.stopped {
                    if !compact {
                        Text(L("看了 %@ 个文件夹，找到 %@ 个",String(result.directories),String(result.discovered))).foregroundStyle(Color.muted)
                    }
                    if result.limited { Text(L(" · 文件太多，没有找完")).foregroundStyle(Color.warn) }
                    if !compact && !result.skippedPaths.isEmpty {
                        DisclosureGroup(L(" · 跳过 %@ 项",String(result.skipped))) {
                            ScrollView { Text(result.skippedPaths.map(compactPath).joined(separator:"\n")).textSelection(.enabled) }.frame(maxHeight:68)
                        }
                    }
                    Text(result.placed > 0 ? L("找到 %@ 个工具，已把 %@ 个放到遥控器，在右上角“⋯”里可以更换。",String(result.added),String(result.placed))
                                           : L("新增 %@ 个工具，已自动分类。",String(result.added)))
                    if result.skipped > 0 { Text(L("有 %@ 个位置无法读取。可手动选择文件夹补充。",String(result.skipped))).foregroundStyle(Color.muted) }
                    if store.quietCount > 0 {
                        Button(L("%@ 个工具可以不弹终端窗口 ›",String(store.quietCount))) {
                            store.show(); store.navigate(.modes); store.discovery = nil
                        }.buttonStyle(.plain).foregroundStyle(Color.link)
                    }
                }
            }.font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                .padding(compact ? 10 : 13).frame(maxWidth:.infinity,alignment:.leading)
                .background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
        }
    }
}
