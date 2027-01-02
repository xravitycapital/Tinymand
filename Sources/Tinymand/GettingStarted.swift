import SwiftUI
import HubCore

extension Store {
    func completeWelcome(folder:URL? = nil,auto:Bool = false) {
        guard data.needsWelcome == true else { return }
        var draft = data
        draft.needsWelcome = nil
        draft.monitor = folder != nil
        draft.watchHomeFolder = false
        draft.roots = folder.map { [$0.standardizedFileURL.path] } ?? []
        guard commitSpaces(draft) else { return }
        startWatching()
        if let folder { startSweep(roots:[folder]) }
        else if auto { startSweep() }
    }

    var recentKeys:[Tool] {
        once("recentKeys") {
            data.items.filter { !$0.isArchived && usageDate($0) != nil }.sorted {
                let a = usageDate($0) ?? .distantPast, b = usageDate($1) ?? .distantPast
                return a == b ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : a > b
            }
        }
    }

    func dragValue(_ item:Tool) -> String {
        [reorderToken,data.activeSpace?.uuidString ?? "default",item.id.uuidString].joined(separator:"|")
    }
    func reorder(_ values:[String],to offset:Int) -> Bool {
        guard values.count == 1,let item = data.pinned.first(where:{ dragValue($0) == values[0] }),
              data.pinned.indices.contains(offset) else { return false }
        var next = data
        next.moveKey(item.id,to:offset,in:data.activeSpace)
        return commitSpaces(next)
    }
    func moveByKey(_ item:Tool,_ direction:Int) {
        guard let current = data.pinned.firstIndex(where:{ $0.id == item.id }) else { return }
        _ = reorder([dragValue(item)],to:current+direction)
    }
}

struct Onboarding:View {
    @EnvironmentObject var store:Store
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Wordmark(); Spacer(); LanguagePicker(compact:true).labelsHidden() }
            Text(L("把第一个工具放上遥控器")).font(.title3.bold()).fixedSize(horizontal:false,vertical:true)
            Text(L("找到后先核对文件，确认不会运行它。")).foregroundStyle(Color.muted)
            Button { store.makeTool() } label: {
                Label(L("做一个工具"),systemImage:"wand.and.stars").frame(maxWidth:.infinity)
            }.buttonStyle(ActionStyle())
            Button {
                store.pickFiles(toPad:true)
                if !store.data.items.isEmpty {store.completeWelcome()}
            } label: {Label(L("已有工具，直接导入"),systemImage:"square.and.arrow.down").frame(maxWidth:.infinity)}
                .buttonStyle(ActionStyle(primary:false))
            Button {
                do {try store.tryFirstTool();store.present(.maker)}
                catch {store.alert(L("保存失败"),L(error.localizedDescription))}
            } label: {Label(L("试用示例（无需 AI）"),systemImage:"doc.text").frame(maxWidth:.infinity)}
                .buttonStyle(ActionStyle(primary:false))
            DisclosureGroup(L("查找已有工具")) {
                VStack(alignment:.leading,spacing:8) {
            Button { store.findProjects() } label: {
                Label(L("发现 AI 工具"),systemImage:"sparkles").frame(maxWidth:.infinity)
            }.buttonStyle(ActionStyle(primary:false))
            Button {
                let picker = NSOpenPanel()
                picker.canChooseDirectories = true
                picker.canChooseFiles = false
                picker.prompt = L("选择项目文件夹")
                if store.ask(picker.runModal) == .OK, let folder = picker.url { store.completeWelcome(folder:folder) }
            } label: { Label(L("选择项目文件夹"),systemImage:"folder").frame(maxWidth:.infinity) }.buttonStyle(ActionStyle(primary:false))
            Text(L("只在所选文件夹查找，以后有新脚本时提醒。可在设置中关闭。")).font(.callout).foregroundStyle(Color.muted)
            Button { store.completeWelcome(auto:true) } label: {
                Label(L("自动查找一次"),systemImage:"magnifyingglass").frame(maxWidth:.infinity)
            }.buttonStyle(ActionStyle(primary:false))
            Text(L("搜索本机和已连接的本地硬盘。搜索结束后不持续监控。")).font(.callout).foregroundStyle(Color.muted)
                }.padding(.top,6)
            }
            HStack {
                Button(L("暂时跳过")) {store.completeWelcome()}.buttonStyle(.plain)
                Spacer()
                Button(L("设置 AI")) {store.openAISetup()}.buttonStyle(.plain).foregroundStyle(Color.link)
            }
        }.fixedSize(horizontal:false,vertical:true)
    }
}

struct ApprovalNotes:View {
    let item:Tool
    let files:[Script]
    @Binding var acceptSpace:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if let name = item.suggestedSpace {
                Toggle(L("确认后加入空间「%@」",name),isOn:$acceptSpace)
            }
            if item.port != nil && item.localPage == nil { Text(L("本地端口") + " · " + String(item.port!)) }
            if item.scriptOpensPage == true { Text(L("脚本会自行打开网页，小令无需再打开")) }
            if let result = item.resultLocation {
                Text((item.reportsResult == true ? L("工具报告的结果") : L("结果位置")) + " · " + compactPath(result.path)).textSelection(.enabled)
            }
            if let before = item.baseline {
                let changes = ReviewBaseline(item,scripts:files).changes(from:before)
                Text(L("与上次确认相比")).fontWeight(.semibold)
                if changes.isEmpty { Text(L("已记录的项目没有变化，仍请核对脚本内容。")) }
                ForEach(changes,id:\.field) { change in
                    Text(L(change.field)).fontWeight(.medium)
                    if !change.removed.isEmpty { Text("− " + change.removed.map { L($0) }.joined(separator:" · ")).foregroundStyle(Color.muted) }
                    if !change.added.isEmpty { Text("+ " + change.added.map { L($0) }.joined(separator:" · ")).foregroundStyle(Color.sea) }
                }
                Text(L("仅比较能识别的静态信息，不代表脚本的全部行为。")).foregroundStyle(Color.muted)
            } else if item.approvedSignals != nil || !item.approved.isEmpty {
                Text(L("旧记录没有完整的对比依据，请核对当前文件。")).foregroundStyle(Color.muted)
            }
        }.font(.callout).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
    }
}
