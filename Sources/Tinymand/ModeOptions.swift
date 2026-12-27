import SwiftUI
import HubCore

extension ModeAdvice {
    var icon: String {
        switch self {
        case .inputForm: "rectangle.and.pencil.and.ellipsis"
        case .canRunQuietly: "moon"
        case .useTerminal: "terminal"
        case .unknown: "questionmark.circle"
        }
    }
    var color: Color {
        switch self {
        case .inputForm, .canRunQuietly: .ink
        case .useTerminal, .unknown: .muted
        }
    }
}

extension Store {
    func switchMode(_ tool:Tool, to target:RunMode) {
        guard var item = data.items.first(where:{ $0.id == tool.id }), item.isScript, !active(item) else {
            alert(L("暂时不能修改"),L("请先关闭服务，再切换运行方式。")); return
        }
        let assessment = ModeAssessment.inspect(item.files)
        if target == .form && assessment.kind != .inputForm {
            alert(L("暂时不能修改"),L("无法确认弹窗输入格式，请保留原方式。")); return
        }
        if target == .managed && assessment.kind != .canRunQuietly {
            alert(L("暂时不能修改"),L(assessment.reason.explanation)); return
        }
        let text:String
        switch target {
        case .terminal: text = L("下次启动会打开终端窗口，方便输入和查看输出。")
        case .managed: text = L("下次启动不再打开终端，网页和应用仍可正常打开。需要输入时，可在这里改回。")
        case .form:
            text = L("运行时先填名称，再把它传给原脚本。不保存输入，不修改脚本或文件权限。")
        }
        guard confirm(L(target.title) + " · " + item.displayKey,text + "\n\n" + L("改完要再确认一次文件，不会马上运行。"),L("确认切换")) else { return }
        guard data.items.contains(item), !active(item) else { return }
        item.mode = target
        let reviewing = scope == .modes
        edit(item)
        if reviewing { navigate(.modes); selected = item.id }
        if data.items.contains(where:{ $0.id == item.id && $0.mode == target }) { tell(L("已更新运行方式")) }
    }
    func finishTrial(_ item: Tool, success:Bool) {
        guard let current = data.items.first(where: { $0.id == item.id }),current == item else { return }
        if success {
            guard confirm(L("试运行已结束"),L("如果效果符合预期，可以把以后启动的方式改为后台。") + "\n\n" + L("改完要再确认一次文件，不会马上运行。"),L("改为后台运行")),
                  data.items.contains(current),!active(current) else { return }
            var saved = current
            saved.mode = .managed
            edit(saved); tell(L("已更新运行方式"))
        } else {
            alert(L("已保留终端运行"),L("试运行未成功或已中断。下次仍按原方式打开，没有自动重试。"))
        }
    }
}

struct AdviceFilter: View {
    @EnvironmentObject var store: Store
    var body: some View {
        ToolbarMenu(icon:"line.3.horizontal.decrease",name:store.modeFilter.map { L($0.title) } ?? L("全部建议"),tint:store.modeFilter == nil ? .muted : .ink) {
            Button(L("全部")) { store.modeFilter = nil; store.selected = nil }
            Divider()
            ForEach(ModeAdvice.allCases,id:\.rawValue) { kind in
                let n = store.data.items.filter { store.includes($0,in:.modes) && store.facts[$0.id]?.advice == kind }.count
                Button { store.modeFilter = kind; store.selected = nil } label: {
                    Label(L(kind.title) + "   " + String(n),systemImage:kind.icon)
                }
            }
        }
    }
}

struct ModeTip: View {
    @EnvironmentObject var store: Store
    var item: Tool
    var body: some View {
        let assessment = store.facts[item.id]?.assessment ?? ModeAssessment(.unknown,.uncertain)
        let kind = assessment.kind
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(L(kind.title),systemImage:kind.icon).fontWeight(.medium)
                Spacer()
                Text(L("当前") + " · " + L(item.mode.title)).font(.caption).foregroundStyle(Color.muted)
            }
            if item.mode == .form && kind == .inputForm {
                Text(L("运行时先填名称，再把它传给原脚本。不保存输入，不修改脚本或文件权限。"))
            } else if item.mode == .managed && kind == .canRunQuietly {
                Text(L("小令在后台运行脚本。网页仍可打开，关闭遥控器窗口不会停止服务。"))
            } else if item.mode == .managed && assessment.reason == .uncertain {
                Text(L("已在后台运行模式。如果工具需要输入，可改回终端。"))
            } else { Text(L(assessment.reason.explanation)) }
            if store.active(item) {
                Text(L("请先关闭服务，再切换运行方式。")).foregroundStyle(Color.muted)
            } else if item.isWorkflow || store.data.referenced(item) {
                Text(L("正在运行或被工作流使用，请先保留。")).foregroundStyle(Color.muted)
            } else {
                if kind == .inputForm && item.mode != .form {
                    Button(L("启用弹窗输入")) { store.switchMode(item,to:.form) }.buttonStyle(ActionStyle(height:30))
                }
                if item.mode != .terminal {
                    Button(L("改回终端运行")) { store.switchMode(item,to:.terminal) }.buttonStyle(ActionStyle(primary:false,height:29))
                } else if kind == .canRunQuietly {
                    Button(L("改为后台运行")) { store.switchMode(item,to:.managed) }.buttonStyle(ActionStyle(primary:false,height:29))
                } else if assessment.reason == .uncertain && !item.isService {
                    Button(store.pending(item) ? L("先确认文件") : L("后台试运行一次")) {
                        if store.pending(item) { store.review(item) }
                        else { store.perform(item,trial:true) }
                    }.buttonStyle(ActionStyle(primary:false,height:29))
                }
            }
        }.font(.callout).foregroundStyle(Color.ink).lineSpacing(3)
            .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
    }
}

struct InputSheet: View {
    @EnvironmentObject var store: Store
    let item: Tool
    let spec: NamePrompt
    @State private var value = ""
    @FocusState private var focused: Bool
    var body: some View {
        let clean = try? spec.validate(value)
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                Glyph(item:item,size:42)
                VStack(alignment:.leading,spacing:3) {
                    Text(item.title).font(.title2.bold()).lineLimit(2)
                    Text(L("弹窗输入 · 不打开终端")).foregroundStyle(Color.muted)
                }
            }
            Rule()
            Text(spec.label).font(.headline).fixedSize(horizontal:false,vertical:true)
            TextField(spec.project ? L("例如：社科基金申报") : L("请填写名称"),text:$value)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
            if !value.isEmpty && clean == nil {
                Text(L("请输入简短名称，只用文字、数字、空格和常用标点。")).foregroundStyle(Color.warn)
            } else {
                Text(L("提交后执行原脚本。不要输入密码、密钥或其他敏感信息。"))
                    .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("确认运行")) {
                    guard let clean, store.data.items.contains(item) else { return }
                    store.sheet = nil
                    DispatchQueue.main.async { store.perform(item,input:clean) }
                }.buttonStyle(ActionStyle()).disabled(clean == nil)
            }
        }.padding(25).sheetWidth(485).onAppear { focused = true }
    }
}
