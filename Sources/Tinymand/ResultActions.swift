import SwiftUI
import HubCore

struct ResultRun {
    let id:UUID
    let location:ResultLocation
    let before:ResultLocation.Snapshot
    let dynamic:Bool
    let channel:ResultChannel?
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
    let location:ResultLocation
    let before:ResultLocation.Snapshot
    let after:ResultLocation.Snapshot
    var change:ResultLocation.Change {
        let now = location.snapshot()
        // A later replacement must not inherit a success label from an earlier run.
        return location.change(since:now == after ? before : now,now:now)
    }
    var title:String {
        let name = URL(fileURLWithPath:location.path).lastPathComponent
        if run.dynamic && location.kind == .folder { return L("未确认本次产生了新文件。") }
        switch change {
        case .created: return L("%@ 已生成",name)
        case .updated: return L("%@ 已更新",name)
        case .folder: return L("运行完成 · %@",name)
        case .unchanged: return L("未确认文件有更新 · %@",name)
        case .missing: return L("未找到结果 · %@",name)
        case .unavailable: return L("无法访问结果 · %@",name)
        }
    }
}

extension ResultLocation {
    var button:String { kind == .folder ? L("打开结果文件夹") : L("在访达中显示") }
}

extension Store {
    func beginResult(_ item:Tool) -> ResultRun? {
        if completedResult?.run.id == item.id { completedResult = nil }
        return ResultRun(item)
    }
    func finishResult(_ run:ResultRun?, success:Bool) {
        defer { run?.channel?.cleanup() }
        guard success, let run, currentRecord(run.id)?.resultLocation == run.location else { return }
        let verified = run.channel?.verifiedFile()
        let target = verified?.0 ?? run.location
        completedResult = CompletedResult(run:run,location:target,before:verified?.1 ?? run.before,after:target.snapshot())
    }
    func revealResult(_ id:UUID, _ location:ResultLocation) {
        let receipt = completedResult.flatMap { $0.run.id == id && $0.run.location == currentRecord(id)?.resultLocation ? $0.location : nil }
        guard currentRecord(id)?.resultLocation == location || receipt == location, location.available else {
            tell(L("找不到结果，请检查结果位置。")); return
        }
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
        let location = result.location
        HStack(spacing:6) {
            VStack(alignment:.leading,spacing:4) {
                Text(result.title).font(.system(size:12.5,weight:.medium)).lineLimit(2).truncationMode(.middle)
                if location.available {
                    Button { store.revealResult(result.run.id,location) } label: {
                        Label(location.button,systemImage:"folder").font(.system(size:12,weight:.medium))
                    }.buttonStyle(ActionStyle(primary:false,height:26))
                } else if let item = store.currentRecord(result.run.id) {
                    Button(L("检查结果位置")) { store.show(item) }.buttonStyle(.plain).foregroundStyle(Color.link)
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
