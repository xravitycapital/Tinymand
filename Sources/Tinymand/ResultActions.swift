import SwiftUI
import HubCore

struct ResultRun {
    let began = Date()
    let id:UUID
    let location:ResultLocation
    let before:ResultLocation.Snapshot
    let dynamic:Bool
    let channel:ResultChannel?
    /// Two tools can target the same file or a reported child of the same folder.
    /// When they overlap there is no reliable way to assign the update.
    func overlaps(_ other:ResultRun) -> Bool {
        guard dynamic || location.kind == .file, other.dynamic || other.location.kind == .file else { return false }
        let a = URL(fileURLWithPath:location.path).resolvingSymlinksInPath()
        let b = URL(fileURLWithPath:other.location.path).resolvingSymlinksInPath()
        func same(_ x:URL,_ y:URL) -> Bool { x.path.caseInsensitiveCompare(y.path) == .orderedSame }
        return same(a,b) || (dynamic && same(a,b.deletingLastPathComponent())) ||
            (other.dynamic && same(b,a.deletingLastPathComponent()))
    }
    init?(_ item:Tool) {
        guard item.isScript, !item.isService, let location = item.resultLocation else { return nil }
        id = item.id
        self.location = location
        before = location.snapshot()
        dynamic = item.reportsResult == true
        channel = dynamic ? ResultChannel(folder:location) : nil
    }
}

struct CompletedResult {
    let run:ResultRun
    let file:RunFile
    let location:ResultLocation
    let before:ResultLocation.Snapshot
    let after:ResultLocation.Snapshot
    var change:ResultLocation.Change {
        let now = location.snapshot()
        // A later replacement must not inherit a success label from an earlier run.
        return location.change(since:now == after ? before : now,now:now)
    }
    func displayedTitle(_ item:Tool) -> String {
        let state = file.current(for:item).state
        return [item.displayKey,L(state.key)].joined(separator:" · ")
    }
}

extension ResultLocation {
    var button:String { kind == .folder ? L("打开结果文件夹") : L("在访达中显示") }
}

extension Store {
    func beginResult(_ item:Tool) -> ResultRun? {
        if completedResult?.run.id == item.id { completedResult = nil }
        guard let run = ResultRun(item) else { return nil }
        for existing in outputWriters.values where run.overlaps(existing) {
            ambiguousOutputs.formUnion([existing.id,run.id])
        }
        outputWriters[item.id] = run
        return run
    }
    func endResult(_ run:ResultRun?) {
        guard let run else { return }
        run.channel?.cleanup()
        outputWriters[run.id] = nil
        ambiguousOutputs.remove(run.id)
    }
    @discardableResult func finishResult(_ run:ResultRun?, success:Bool) -> RunFile? {
        defer { endResult(run) }
        guard success, let run, let item = currentRecord(run.id),item.resultLocation == run.location,
              (item.reportsResult == true) == run.dynamic else { return nil }
        let report = run.channel?.reportedFile()
        let target = report?.0 ?? run.location
        let after = report?.2 ?? target.snapshot()
        let before:ResultLocation.Snapshot = ambiguousOutputs.contains(run.id) ? .unavailable : (report?.1 ?? run.before)
        let file = RunFile(configuration:run.location,dynamic:run.dynamic,target:target,
                           before:before,after:after,began:run.began)
        completedResult = CompletedResult(run:run,file:file,location:target,before:before,after:after)
        return file
    }
    /// A configured location is not a promise about its contents.
    func revealResult(_ id:UUID, _ location:ResultLocation) {
        guard let item = currentRecord(id), !pending(item), item.resultLocation == location, location.available else {
            tell(L("找不到结果，请检查结果位置。")); return
        }
        showLocation(location)
    }
    func revealRecorded(_ record:HubCore.Record) {
        guard let item = currentRecord(record.tool), !pending(item),
              let saved = data.history.first(where:{ $0.id == record.id && $0.tool == item.id }),
              let location = saved.outputState(for:item).file else {
            tell(L("未核实")); return
        }
        showLocation(location)
    }
    private func showLocation(_ location:ResultLocation) {
        if location.kind == .folder {
            NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:location.path)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:location.path)])
        }
    }
}

struct ResultCard: View {
    @EnvironmentObject var store:Store
    let result:CompletedResult
    var body: some View {
        HStack(spacing:6) {
            if let item = store.currentRecord(result.run.id) {
                let verified = result.file.current(for:item).file
                VStack(alignment:.leading,spacing:4) {
                    Text(result.displayedTitle(item)).font(.system(size:12.5,weight:.medium)).lineLimit(2).truncationMode(.middle)
                    if let location = verified, let row = store.lastStart(item.id), row.runFile == result.file, !store.pending(item) {
                        Text(URL(fileURLWithPath:location.path).lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted)
                        Button { store.revealRecorded(row) } label: {
                            Label(location.button,systemImage:"folder").font(.system(size:12,weight:.medium))
                        }.buttonStyle(ActionStyle(primary:false,height:26))
                    } else if result.run.location.kind == .folder && result.run.location.available && !store.pending(item) {
                        Button(L("打开结果文件夹")) { store.revealResult(item.id,result.run.location) }.buttonStyle(.plain)
                    } else {
                        Button(L("检查结果位置")) { store.show(item) }.buttonStyle(.plain).foregroundStyle(Color.link)
                    }
                }
            }
            Spacer(minLength:0)
            SmallButton(icon:"xmark",name:L("关闭提示")) { store.completedResult = nil }
        }.font(.callout).padding(10).background(Color.white.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
    }
}

struct ResultPicker: View {
    @EnvironmentObject var store:Store
    @Binding var location:ResultLocation?
    @Binding var name:String
    @Binding var reports:Bool?
    var body: some View {
        HStack(spacing:10) {
            Text(L("结果位置"))
            if let location {
                Text(compactPath(location.path)).lineLimit(1).truncationMode(.middle).help(location.path)
                Spacer()
                Button(L("移除")) { self.location = nil; name = ""; reports = nil }
            } else {
                Text(L("可选 · 固定文件或文件夹")).foregroundStyle(Color.muted)
                Spacer()
            }
            Button(L("选择…")) {
                let picker = NSOpenPanel()
                picker.canChooseDirectories = true
                picker.canChooseFiles = true
                picker.resolvesAliases = false
                picker.message = L("选一个固定结果文件或文件夹。小令只查看这个位置，不会扫描文件夹。")
                guard picker.runModal() == .OK, let url = picker.url?.standardizedFileURL else { return }
                let value = ResultLocation(path:url.path,kind:url.hasDirectoryPath ? .folder : .file)
                guard value.available else {
                    store.alert(L("请检查输入"),L("请选择普通文件或文件夹，不能选择替身、符号链接或应用。"))
                    return
                }
                location = value
                name = ""
                reports = nil
            }
        }
        if location?.kind == .folder {
            Toggle(L("文件名每次不同，由工具报告结果"),isOn:Binding(get:{ reports == true },set:{ reports = $0 ? true : nil; name = "" }))
            if reports == true {
                Text(L("工具需要把文件名写入 TINYMAND_RESULT_FILE。只核对选定文件夹的第一层。")).font(.caption).foregroundStyle(Color.muted)
            } else { TextField(L("可选 · 填写固定文件名，留空则打开文件夹"),text:$name).textFieldStyle(.roundedBorder) }
        }
    }
}
