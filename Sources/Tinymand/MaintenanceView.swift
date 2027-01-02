import SwiftUI
import HubCore

extension Store {
    var mayReplaceLibrary:Bool {
        writable && !working && sweepTask == nil && processes.isEmpty && terminals.isEmpty &&
        flows.isEmpty && pageRequests.isEmpty && stopChecks.isEmpty && stopping.isEmpty && !loadingKit
    }

    func applyMaintenance(_ next:Catalog,restoring:Bool) throws {
        guard mayReplaceLibrary else { throw Issue("请先等当前任务结束。") }
        var draft = next
        if restoring {
            // Never let old, still-running probes or queued work mutate a restored catalog.
            guard online.isEmpty && !checking else { throw Issue("请先关闭运行中的服务，等检查完成后再恢复。") }
            draft.shortcut = data.shortcut
            draft.keepLogs = data.keepLogs
            draft.completionAlerts = data.completionAlerts
        }
        _ = try library.replaceSafely(draft)
        libraryRevision = UUID()
        removalReceipt=nil
        factGeneration += 1
        traceTask?.cancel(); traceTask = nil
        tracing = []
        data = draft
        if restoring { UserDefaults.standard.removeObject(forKey:"watchedUpTo") }
        memory.forget()
        changed = []; observations = [:]; probed = []; online = []
        pageIssues = [:]; webOwners = [:]; facts = [:]
        maker = MakerDraft()
        runStarts = [:]; completedResult = nil; trouble = nil; discovery = nil
        sheet = nil
        navigate(.pending)
        startWatching()
        refreshFacts()
        if refreshEnabled { surface.publish(self); badge?(!draft.arrived.isEmpty); check() }
        tell(L("已保存。请重新确认标为待确认的工具，未运行任何脚本。"),seconds:9)
    }
}

struct MaintenanceView:View {
    @EnvironmentObject var store:Store
    @State private var backup:ManualBackup?
    @State private var repair:ProjectRepair?
    @State private var selected = Set<UUID>()
    @State private var busy = false
    @State private var message = ""
    @State private var snapshot:Data?
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Text(L("备份与修复")).font(.title2.bold())
                Spacer()
                Button(L("关闭提示")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            if let backup {
                Text(L("核对要恢复的内容")).font(.headline)
                Text(L("%@ 个工具 · %@ 个工作空间",String(backup.catalog.items.count),String(backup.catalog.spaces.count)))
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(backup.catalog.spaces) { space in Label(space.name,systemImage:"square.grid.2x2") }
                        ForEach(backup.catalog.items) { item in
                            VStack(alignment:.leading) {
                                Text(item.title).fontWeight(.medium)
                                if !item.isWorkflow { Text(compactPath(item.path)).font(.caption).foregroundStyle(Color.muted) }
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:185)
                Text(L("会替换当前按键、空间和历史，先在资料库的 Backups 中保留原资料。不会覆盖脚本文件。恢复后关闭目录监控和对话匹配，所有工具重新审核。")).foregroundStyle(Color.warn)
                actions(L("确认恢复")) { restore(backup) }
            } else if let repair {
                Text(L("逐项核对新的文件位置")).font(.headline)
                Text(compactPath(repair.root.path)).lineLimit(1).truncationMode(.middle)
                if repair.limited { Text(L("只检查了部分文件，请逐项核对。")).foregroundStyle(Color.warn) }
                if repair.rows.isEmpty { Text(L("没有需要重新定位的脚本。")) }
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:10) {
                        ForEach(repair.rows) { row in
                            Toggle(isOn:Binding(get:{ selected.contains(row.id) },set:{ if $0 { selected.insert(row.id) } else { selected.remove(row.id) } })) {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(row.original.title + " · " + L(row.state.rawValue)).fontWeight(.medium)
                                    Text(row.original.files.map(compactPath).joined(separator:"\n")).foregroundStyle(Color.muted)
                                    if !row.paths.isEmpty { Text("→ " + row.paths.map(compactPath).joined(separator:"\n→ ")).foregroundStyle(Color.sea) }
                                }.font(.callout).fixedSize(horizontal:false,vertical:true)
                            }.disabled(!row.selectable)
                            Rule()
                        }
                    }
                }.frame(height:225)
                Text(L("保留按键、历史和工作空间。更换后，脚本及相关工作流都需重新确认。"))
                actions(L("更新 %@ 个按键",String(selected.count))) {
                    do { try store.applyMaintenance(repair.applying(selected,to:store.data),restoring:false) }
                    catch { message = L(error.localizedDescription) }
                }
            } else {
                Text(L("本机手动备份")).font(.headline)
                Text(L("保存名称、路径、按键顺序、运行设置、次数和工作空间。备份未加密，请妥善保管。不含实际脚本、对话、日志或信任记录。"))
                HStack {
                    Button(L("保存备份…"),action:export).buttonStyle(ActionStyle())
                    Button(L("恢复备份…"),action:load).buttonStyle(ActionStyle(primary:false))
                    Button(L("查看安全副本")) {
                        let folder = store.library.folder.appendingPathComponent("Backups")
                        NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:FileManager.default.fileExists(atPath:folder.path) ? folder.path : store.library.folder.path)
                    }.buttonStyle(.plain)
                }
                Rule()
                Text(L("项目文件夹搬家了？")).font(.headline)
                Text(L("在新目录中匹配找不到的脚本。先看对应关系，重名或冲突的项目不会自动替换。"))
                Button(L("选择新文件夹并预览…"),action:locate).buttonStyle(ActionStyle(primary:false))
                if busy { ProgressView().controlSize(.small) }
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.sea).textSelection(.enabled) }
            if !store.mayReplaceLibrary { Text(L("请先等当前任务结束。")).foregroundStyle(Color.muted) }
        }.fixedSize(horizontal:false,vertical:true).padding(24).frame(width:555)
    }

    private func actions(_ title:String,apply:@escaping () -> Void) -> some View {
        HStack {
            Button(L("返回")) { backup = nil; repair = nil; message = "" }.buttonStyle(ActionStyle(primary:false))
            Spacer()
            Button(title,action:apply).buttonStyle(ActionStyle()).disabled(!store.mayReplaceLibrary || (repair != nil && selected.isEmpty))
        }
    }
    private func export() {
        let picker = NSSavePanel()
        picker.nameFieldStringValue = "Tinymand-"+Date.now.formatted(.iso8601.year().month().day())+".tinymandbackup"
        guard picker.runModal() == .OK,let url = picker.url else { return }
        do {
            try ManualBackup(store.data).write(to:url)
            _ = try ManualBackup.read(url)
            message = L("已保存并核对备份。")
        } catch { message = L(error.localizedDescription) }
    }
    private func load() {
        let picker = NSOpenPanel()
        guard picker.runModal() == .OK,let url = picker.url else { return }
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            snapshot = try encoder.encode(store.data)
            backup = try ManualBackup.read(url)
            message = ""
        } catch { message = L(error.localizedDescription) }
    }
    private func restore(_ value:ManualBackup) {
        guard store.confirm(L("替换当前资料库？"),L("请先确认备份来自可信来源。恢复不会运行任何工具。"),L("确认恢复")) else { return }
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            guard try encoder.encode(store.data) == snapshot else { throw Issue("资料库已变化，请重新预览。") }
            try store.applyMaintenance(value.catalog,restoring:true)
        } catch { message = L(error.localizedDescription) }
    }
    private func locate() {
        guard !busy else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false; picker.canChooseDirectories = true
        guard picker.runModal() == .OK,let url = picker.url else { return }
        busy = true; message = ""
        let catalog = store.data
        Task {
            defer { busy = false }
            do {
                let preview = try await Task.detached(priority:.utility) { try ProjectRepair(catalog:catalog,root:url) }.value
                selected = Set(preview.rows.filter { $0.state == .matched }.map(\.id))
                repair = preview
            } catch { message = L(error.localizedDescription) }
        }
    }
}
