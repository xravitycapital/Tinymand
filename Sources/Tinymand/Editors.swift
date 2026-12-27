import SwiftUI
import HubCore

struct TargetReview: View {
    @EnvironmentObject var store: Store
    let item: Tool
    var returnToFlow:(()->Void)? = nil
    @State private var child:Tool?
    @State private var files:[Script] = []
    @State private var needsReview:Set<UUID> = []
    @State private var token: String?
    @State private var acceptSpace = true
    @State private var issue = ""
    @State var done = false
    var body: some View {
        if let step = child {
            if step.isScript {
                FirstUse(item:step,files:files,returnToFlow:finishStep)
            } else {
                AnyView(TargetReview(item:step,returnToFlow:finishStep))
            }
        } else if done { ReadyStep(id:item.id) } else { check }
    }
    private func reviewStep(_ step:Tool) {
        guard step.canBeStep && !store.busy(step) else { return }
        do {
            files = step.isScript ? try step.files.map(Script.read) : []
            child = step
        } catch { issue = error.localizedDescription }
    }
    private func finishStep() { child = nil; files = []; refresh() }
    private func refresh() {
        issue = ""; token = nil
        needsReview = Set(store.data.items.compactMap { step -> UUID? in
            guard item.action?.steps.contains(step.id) == true else { return nil }
            return (try? step.validateTrust()) == nil ? step.id : nil
        })
        do { token = try store.data.reviewToken(for:item) }
        catch { issue = needsReview.isEmpty ? error.localizedDescription : L("请逐个确认上面的步骤，再确认工作流。") }
    }
    private var check: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                Glyph(item:item,size:42)
                VStack(alignment:.leading,spacing:3) {
                    Text(L("第一次使用「%@」",item.displayKey)).font(.title2.bold()).lineLimit(2)
                    Text(item.isWorkflow ? L("会按下面的顺序一步步执行。") : L("这是你想打开的吗？")).foregroundStyle(Color.muted)
                }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if item.isWorkflow {
                        ForEach(Array((item.action?.steps ?? []).enumerated()),id:\.offset) { index,id in
                            if let step = store.data.items.first(where:{ $0.id == id }) {
                                HStack {
                                    Text("\(index+1).  " + step.title).fontWeight(.medium)
                                    Spacer()
                                    if !step.canBeStep {
                                        Text(L("步骤不兼容")).foregroundStyle(Color.warn)
                                    } else if needsReview.contains(id) {
                                        Button(L("去确认这一步")) { reviewStep(step) }.disabled(store.busy(step))
                                    } else {
                                        Label(L("已确认"),systemImage:"checkmark.circle").foregroundStyle(Color.muted)
                                    }
                                }
                                Text(compactPath(step.path)).foregroundStyle(Color.muted).textSelection(.enabled)
                                Rule()
                            } else { Text(L("步骤缺失")).foregroundStyle(Color.warn) }
                        }
                    } else {
                        Text(item.kind.caption).foregroundStyle(Color.muted)
                        Text(compactPath(item.path)).textSelection(.enabled)
                        Text(L("会用系统默认的程序打开。不确定来源就先取消。")).foregroundStyle(Color.muted)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:item.isWorkflow ? 220 : 116)
            if let name = item.suggestedSpace { Toggle(L("确认后加入空间「%@」",name),isOn:$acceptSpace) }
            if !issue.isEmpty { Text(L(issue)).foregroundStyle(Color.warn) }
            HStack {
                Text(L("确认不会运行它")).font(.caption).foregroundStyle(Color.muted)
                Spacer()
                Button(L("取消")) { if let returnToFlow { returnToFlow() } else { store.sheet = nil } }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("没问题，确认")) { if let token, store.acceptTarget(item,token:token,acceptSpace:acceptSpace) { if let returnToFlow { returnToFlow() } else { done = true } } }
                    .disabled(token == nil).buttonStyle(ActionStyle())
            }
        }.padding(24).sheetWidth(500).onAppear(perform:refresh)
    }
}

struct WorkflowEditor: View {
    @EnvironmentObject var store: Store
    @State var item: Tool
    @State private var ids: [UUID] = []
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("把几个步骤连起来")).font(.title2.bold())
            TextField(L("名称"),text:$item.title).textFieldStyle(.roundedBorder)
            TextField(L("分类"),text:$item.category).textFieldStyle(.roundedBorder)
            HStack {
                Text(L("按顺序执行")).font(.headline)
                Spacer()
                Menu(L("添加步骤")) {
                    ForEach(store.data.items.filter { !$0.isArchived && $0.canBeStep && !ids.contains($0.id) }) { entry in
                        Button(entry.title + " · " + (entry.isService ? L("等待就绪…") : entry.folderName)) { ids.append(entry.id) }
                    }
                }.fixedSize().disabled(ids.count >= 20)
            }
            ScrollView {
                VStack(spacing:9) {
                    ForEach(Array(ids.enumerated()),id:\.element) { i,id in
                        HStack {
                            Text("\(i+1)").monospacedDigit().foregroundStyle(Color.muted)
                            Text(store.data.items.first(where:{ $0.id == id })?.title ?? L("步骤缺失")).lineLimit(1)
                            Spacer()
                            SmallButton(icon:"chevron.up",name:L("前移")) { ids.swapAt(i,i-1) }.disabled(i == 0)
                            SmallButton(icon:"chevron.down",name:L("后移")) { ids.swapAt(i,i+1) }.disabled(i+1 == ids.count)
                            SmallButton(icon:"minus.circle",name:L("移除")) { ids.remove(at:i) }
                        }
                        Rule()
                    }
                }
            }.frame(height:190)
            Text(L("可添加应用、文档、后台脚本和已设端口或系统服务名称的后台服务。每步需确认。服务就绪后继续，超时或失败会停止后续步骤。取消不会关闭服务。"))
                .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("保存")) {
                    item.action = ToolAction(.workflow,steps:ids)
                    store.saveFlow(item)
                }.buttonStyle(ActionStyle()).disabled(ids.isEmpty || item.title.trimmingCharacters(in:.whitespaces).isEmpty || item.category.isEmpty)
            }
        }.padding(24).frame(width:535).onAppear { ids = item.action?.steps ?? [] }
    }
}

struct ImportLayout: View {
    @EnvironmentObject var store: Store
    var layout: HubCore.Layout
    @State private var paths: [String:String] = [:]
    @State private var selected = Set<String>()
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(L("导入按键布局")).font(.title2.bold())
                Spacer()
                Button(L("全选")) { selected = Set(layout.keys.map(\.id)) }
                Button(L("全不选")) { selected = [] }
            }
            Text(L("选择要导入的按键，再指定对应的文件。不会覆盖现有工具。导入后需要重新确认。"))
                .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:13) {
                    ForEach(layout.keys) { key in
                        HStack {
                            Toggle(key.title,isOn:Binding(get:{selected.contains(key.id)},set:{ on in
                                if on { selected.insert(key.id) } else { selected.remove(key.id) }
                            }))
                            Spacer()
                            Text(L(key.category) + " · " + key.kind.caption).foregroundStyle(Color.muted)
                        }
                        if selected.contains(key.id) {
                            if let target = key.target { bindKey(target,kind:key.kind,label:key.kind == .script ? L("运行脚本") : key.kind.caption) }
                            if let stop = key.stop { bindKey(stop,kind:.script,label:L("停止脚本")) }
                            if key.kind == .workflow {
                                Text(key.steps.compactMap { id in layout.keys.first(where:{ $0.id == id })?.title }.joined(separator:" → ")).foregroundStyle(Color.muted)
                            }
                        }
                        Rule()
                    }
                }
            }
            HStack {
                Text("\(selected.count) / \(layout.keys.count)").monospacedDigit()
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("导入")) {
                    do {
                        let old = store.data
                        store.data = try layout.restored(bindings:paths,selected:selected,into:old)
                        guard store.save() else { store.data = old; return }
                        store.sheet = nil; store.refreshFacts(); store.navigate(.pending)
                    } catch { store.alert(L("导入失败"),error.localizedDescription) }
                }.buttonStyle(ActionStyle()).disabled(selected.isEmpty)
            }
        }.padding(24).frame(width:610,height:520)
            .onAppear { selected = Set(layout.keys.map(\.id)) }
    }
    func bindKey(_ key: String,kind: ActionKind,label: String) -> some View {
        HStack {
            Text(label)
            Text(paths[key].map(compactPath) ?? L("未绑定")).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(L("选择…")) {
                let p = targetPanel(kind)
                if p.runModal() == .OK { paths[key] = p.url?.standardizedFileURL.path }
            }
        }.padding(.leading,20)
    }
}
