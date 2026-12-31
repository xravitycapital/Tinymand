import SwiftUI
import HubCore

/// The idea and the eventual public post have different fields. Keep the
/// working draft in this session, including while the user switches apps.
struct MakerDraft {
    enum Step:Int,CaseIterable {
        case idea, test, publish
        var label:String { ["说需求","导入试用","分享社区"][rawValue] }
    }
    var step=Step.idea
    var assistant="Codex", goal="", input="", output="", prompt=""
    var candidate:MakerCandidate?
    var selected:UUID?
    var name="", example="", includeCode=false
    var preview:SharedTool?
    var account="", message=""
    var sending=false

    func generate() throws -> String {
        func clean(_ v:String) -> String { v.trimmingCharacters(in:.whitespacesAndNewlines) }
        guard !clean(goal).isEmpty else { throw Issue("想让它帮你做什么？") }
        let zh=LocaleSettings.code.hasPrefix("zh")
        var text=[assistant+" · Tinymand · macOS",L("想让它帮你做什么？")+"\n"+clean(goal)]
        if !clean(input).isEmpty { text.append(L("手上有什么？")+"\n"+clean(input)) }
        if !clean(output).isEmpty { text.append(L("希望得到什么？")+"\n"+clean(output)) }
        text.append(zh ?
            "先用虚构输入展示预期结果，说明文件读写范围和风险。不清楚的地方先问我。请在项目中新建独立文件夹，交付一个可执行的 UTF-8 Tool.sh，首行 #!/bin/sh，第二行 # Title: 简短名称。按脚本自身位置找到同目录的 Input 和 Reports，创建这两个文件夹，在 Input 放无隐私的测试样例。不要执行脚本、读取真实数据、联网、安装依赖、更改安全设置或覆盖原件。" :
            "Answer in the language of my request. Show the expected result with fictional input. Explain permissions and risks. Ask about unclear details first. Create a new project folder with ONE executable UTF-8 Tool.sh for macOS. Begin with #!/bin/sh and a second line # Title: followed by a short name. Create sibling Input and Reports folders relative to the script and include synthetic test data in Input. Do not run, read personal data, install dependencies, access the network, change security settings or overwrite originals.")
        text.append(zh ?
            "支持后台无交互运行。有文件结果时写入 $TINYMAND_RESULT_DIR（未设置则用 Reports）。只把本次结果的单个文件名用 UTF-8 写入 $TINYMAND_RESULT_FILE 指定的回执（如已设置）。失败退出码非零，不能报告旧文件。告诉我文件夹位置，如何核对脚本，以及首次、重复、输入变化和错误时的预期结果。若不能直接创建文件，给出完整源码和保存步骤。" :
            "Run non-interactively. For file outputs write inside $TINYMAND_RESULT_DIR (fallback Reports). If set, write only the direct child file name as UTF-8 to the receipt at $TINYMAND_RESULT_FILE. Never report stale output. Exit nonzero on failure. Tell me where to find the folder, how to review the script and how to check first, repeated, changed and invalid inputs. If you cannot create files, provide full code and save instructions.")
        return text.joined(separator:"\n\n")
    }

    mutating func select(_ id:UUID) {
        if selected != id {
            name=""; example=""; includeCode=false; preview=nil
        }
        candidate=nil; selected=id; message=""
    }
}

extension Store {
    var building:Tool? { maker.selected.flatMap(currentRecord).flatMap { MakerCandidate.eligible($0) ? $0 : nil } }
    func makeTool(_ item:Tool?=nil) {
        guard !maker.sending else { return }
        if let item {
            maker.select(item.id)
            maker.step = !busy(item) && item.testedRun(in:data) != nil ? .publish : .test
        }
        if maker.step == .publish && building == nil { maker.step = .test }
        present(.maker)
    }
    func inspectMadeTool(_ url:URL) throws {
        maker.candidate = try MakerCandidate(url,in:data)
        maker.step = .test;maker.message=""
    }
    func importMadeTool() throws {
        guard let candidate=maker.candidate,!working,sweepTask==nil,!loadingKit else { throw Issue("请先等当前任务结束。") }
        let next=try candidate.importing(into:data)
        if !candidate.existing {
            guard commitSpaces(next) else { throw Issue("保存失败") }
            refreshFacts()
        }
        maker.select(candidate.tool.id)
        navigate(.all);selected=candidate.tool.id
    }
    func makePreview() throws -> SharedTool {
        guard let item=building,!busy(item),!pending(item) else { throw Issue("请先试运行当前版本") }
        return try SharedTool(item:item,catalog:data,name:maker.name,example:maker.example,
                              includeCode:maker.includeCode,localized:{ L($0) })
    }
    func publishMaker(_ snapshot:SharedTool,transport:(Data) async throws -> Data) async throws -> URL {
        guard !maker.sending, !maker.account.isEmpty, maker.preview==snapshot else { throw Issue("请先试运行当前版本") }
        maker.sending=true
        defer { maker.sending=false }
        return try await community.publish(snapshot,account:maker.account,recheck:{try makePreview()},transport:transport)
    }
}

struct MakerPanel:View {
    @EnvironmentObject var store:Store
    @State private var confirmedRun:UUID?
    @State private var drag=false
    @FocusState private var writing:Bool
    private var draft:MakerDraft { store.maker }
    private var item:Tool? { store.building }
    private var direct:Bool { Community.executable != nil && Bundle.main.bundleIdentifier=="xyz.xravity.taprow" }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Label(L("做别的工具"),systemImage:"wand.and.stars").font(.title2.bold())
                Spacer()
                if draft.step == .idea && !draft.goal.isEmpty {
                    Button(L("清空…")) { store.maker=MakerDraft() }.buttonStyle(.plain).foregroundStyle(Color.muted)
                }
                SmallButton(icon:"xmark",name:L("关闭窗口")) { store.sheet=nil }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing:5) {
                ForEach(MakerDraft.Step.allCases,id:\.rawValue) { step in
                    let current=draft.step==step
                    Button { go(step) } label: {
                        HStack(spacing:7) {
                            Text(String(step.rawValue+1)).font(.system(size:11,weight:.bold))
                                .frame(width:20,height:20).background(Color.white.opacity(0.08),in:Circle())
                            Text(L(step.label)).lineLimit(2).minimumScaleFactor(0.8)
                        }.frame(maxWidth:.infinity,minHeight:38)
                            .background(current ? Color.sea.opacity(0.13) : Color.quiet,in:RoundedRectangle(cornerRadius:9))
                            .foregroundStyle(current ? Color.sea : .muted)
                    }.buttonStyle(.plain).disabled(step == .publish && (item == nil || draft.candidate != nil))
                }
            }
            if !draft.message.isEmpty { Text(draft.message).font(.callout).foregroundStyle(Color.sea).fixedSize(horizontal:false,vertical:true) }
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    switch draft.step {
                    case .idea: idea
                    case .test: testing
                    case .publish: sharing
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,3).padding(.vertical,3)
            }.id(draft.step)
        }.padding(23).frame(width:582,height:570)
            .disabled(draft.sending).interactiveDismissDisabled(draft.sending)
            .overlay { if drag { RoundedRectangle(cornerRadius:14).stroke(Color.sea,lineWidth:3) } }
            .dropDestination(for:URL.self) { urls,_ in
                guard urls.count==1,let url=urls.first,url.isFileURL,!draft.sending else { return false }
                attempt { try store.inspectMadeTool(url) }; return true
            } isTargeted: { drag=$0 }
    }
    private func go(_ step:MakerDraft.Step) { store.maker.step=step; store.maker.message="" }
    private func attempt(_ body:() throws -> Void) {
        do { store.maker.message="";try body() }
        catch { store.maker.message=L(error.localizedDescription) }
    }
    private func copy(_ text:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
    }
    private func fullButton(_ text:String,_ icon:String,primary:Bool=true,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Label(text,systemImage:icon).frame(maxWidth:.infinity)
        }.buttonStyle(ActionStyle(primary:primary,height:38))
    }
    private func note(_ text:String) -> some View {
        Text(text).font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
    }
    private func inputField(_ label:String,_ value:Binding<String>,limit:Int,lines:Int=1) -> some View {
        TextField(label,text:Binding(get:{value.wrappedValue},set:{value.wrappedValue=String($0.prefix(limit))}),axis:.vertical)
            .textFieldStyle(.plain).lineLimit(lines...max(lines,4)).padding(10).background(Color.quiet,in:RoundedRectangle(cornerRadius:9))
            .accessibilityLabel(label)
    }
    private func codeBox(_ value:String,_ height:CGFloat) -> some View {
        ScrollView { Text(verbatim:value).textSelection(.enabled).font(.system(size:12,design:.monospaced))
            .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(11)
        }.environment(\.layoutDirection,.leftToRight).frame(height:height).background(Color.quiet,in:RoundedRectangle(cornerRadius:10))
    }
    @ViewBuilder private var idea:some View {
        if draft.prompt.isEmpty {
            HStack {
                Text(L("想让它帮你做什么？")).font(.headline)
                Spacer()
                Button(L("填入示例")) {
                    store.maker.goal=L("按类型整理文件，保留原件")
                    store.maker.input=L("五个示例文件")
                    store.maker.output=L("分类副本和一份清单")
                }.buttonStyle(.plain).foregroundStyle(Color.sea)
            }
            inputField(L("按类型整理文件，保留原件"),$store.maker.goal,limit:480,lines:2).focused($writing)
            Text(L("手上有什么？")+" · "+L("可选")).font(.callout)
            inputField(L("五个示例文件"),$store.maker.input,limit:240)
            Text(L("希望得到什么？")+" · "+L("可选")).font(.callout)
            inputField(L("分类副本和一份清单"),$store.maker.output,limit:240)
            Picker(L("助手"),selection:$store.maker.assistant) {
                Text("Codex").tag("Codex"); Text("Claude").tag("Claude")
            }.pickerStyle(.segmented)
            note(L("只用虚构例子。提示词不会自动发送。"))
            fullButton(L("生成提示词"),"text.badge.plus") { attempt {
                    store.maker.prompt=try draft.generate()
                    store.maker.candidate=nil;store.maker.selected=nil;store.maker.preview=nil
                    store.maker.name="";store.maker.example="";store.maker.includeCode=false
                } }
            Button(L("已有工具，直接导入")+" ›") {go(.test)}.buttonStyle(.plain).foregroundStyle(Color.sea)
        } else {
            Text(L("提示词")+" · "+draft.assistant).font(.headline)
            TextEditor(text:$store.maker.prompt).font(.body).scrollContentBackground(.hidden)
                .padding(10).frame(height:250).background(Color.quiet,in:RoundedRectangle(cornerRadius:9))
            note(L("复制后粘贴给助手，做好后回到这里。"))
            fullButton(L("复制提示词")+" · "+draft.assistant,"doc.on.doc") {
                copy(draft.prompt);go(.test);store.maker.message=L("复制后粘贴给助手，做好后回到这里。")
            }
            Button(L("返回")) { store.maker.prompt="" }.buttonStyle(.plain)
        }
    }
    @ViewBuilder private var testing:some View {
        if let c=draft.candidate {
            Text(c.tool.title).font(.headline)
            Text(verbatim:compactPath(c.tool.path)).textSelection(.enabled)
            if let file=c.tool.resultLocation { note(L("结果位置")+" · "+compactPath(file.path)) }
            note(L(c.existing ? "这个工具已经在列表里" : "只登记，稍后逐项审核。不会运行或覆盖已有工具。"))
            fullButton(L(c.existing ? "查看工具" : "导入工具"),"square.and.arrow.down") { attempt { try store.importMadeTool() } }
            Button(L("取消")) {store.maker.candidate=nil}
        } else {
            if let item { testItem(item) }
            else {
                Text(L("导入做好的工具")).font(.title3.bold())
                note(L("选择助手交付的脚本或文件夹。也可以直接拖进来。"))
                Text(".sh   .command   .zsh   .bash").font(.callout.monospaced())
            }
            if item.map({!store.busy($0)}) ?? true {
                fullButton(L("选择文件或文件夹"),"folder",primary:item==nil) {
                    let pick=NSOpenPanel()
                    pick.canChooseFiles=true;pick.canChooseDirectories=true;pick.resolvesAliases=false
                    if store.ask(pick.runModal) == .OK,let url=pick.url { attempt {try store.inspectMadeTool(url)} }
                }
                let available=store.data.items.filter(MakerCandidate.eligible)
                if !available.isEmpty {
                    Menu(L("从已有工具选择")) {
                        ForEach(available) { t in
                            Button(t.title+" · "+t.folderName) {store.maker.select(t.id)}
                        }
                    }
                }
                if !draft.prompt.isEmpty {
                    Button(L("复制提示词")+" · "+draft.assistant) {copy(draft.prompt); store.maker.message=L("复制后粘贴给助手，做好后回到这里。")}
                        .buttonStyle(.plain).foregroundStyle(Color.sea)
                }
            }
        }
    }
    @ViewBuilder private func testItem(_ t:Tool) -> some View {
        Text(t.title).font(.headline)
        Text(verbatim:compactPath(t.path)).font(.caption).textSelection(.enabled).foregroundStyle(Color.muted)
        if store.busy(t) {
            HStack {ProgressView().controlSize(.small); Text(L("执行中"))}
            if store.processes[t.id] != nil {Button(L("中断")) {store.cancel(t)}}
        } else if let script=try? Script.read(t.path) {
            if store.pending(t) || !t.trusts([script]) {
                note(L("找到后先核对文件，确认不会运行它。"))
                if !script.risks.isEmpty {Text(script.risks.map{L($0)}.joined(separator:" · ")).foregroundStyle(Color.warn)}
                codeBox(script.source,154)
                if let result=t.resultLocation {note(L("结果位置")+" · "+compactPath(result.path))}
                note(L(t.mode.title))
                if !script.executable { note(L("脚本没有执行权限，请在访达中核实文件权限。")) }
                fullButton(L("确认并保留按键"),"checkmark") {
                    attempt {
                        guard try Script.read(t.path).digest==script.digest else {throw Issue("文件或配置已变更，请重新审核。")}
                        if store.approve(t,[script]) {store.maker.message=L("已确认，可以使用了")}
                    }
                }.disabled(!script.executable)
            } else {
                let passed=t.testedRun(in:store.data)
                if let r=store.lastStart(t.id) {
                    RunDetails(summary:RunSummary(r,item:t),withHeading:true)
                    if r.failed {
                        if !r.output.isEmpty {codeBox(String(r.output.suffix(600)),70)}
                        if store.fixable(r) { Button(L("交给助手修")) {store.askForHelp(r)} }
                    }
                    if r.outcome == .success && passed == nil && t.resultLocation != nil {note(L("请核对结果位置，用新样例再试。"))}
                }
                note(L("试运行会真的执行脚本，请只用样例或副本。"))
                if passed != nil { fullButton(L("预览分享"),"square.and.arrow.up") {go(.publish)} }
                fullButton(L("试运行"),"play.fill",primary:passed==nil) {
                    store.maker.message=""
                    guard let live=store.currentRecord(t.id),live==t else {store.maker.message=L("文件或配置已变更，请重新审核。");return}
                    store.maker.includeCode=false;store.maker.preview=nil
                    confirmedRun=nil
                    store.perform(live)
                }
                Button(L("编辑工具")) {store.sheet = .edit(t)}.buttonStyle(.plain)
            }
        } else {note(L("文件不可用，请检查路径和访问权限"))}
    }
    @ViewBuilder private var sharing:some View {
        if let item,!store.busy(item),!store.pending(item),let run=item.testedRun(in:store.data) {
            if let link=store.community.links[run.id] {
                Label(L("已发布"),systemImage:"checkmark.circle.fill").foregroundStyle(Color.sea)
                Link(L("查看帖子"),destination:link)
                Button(L("做别的工具")) {store.maker=MakerDraft()}
            } else if store.community.attempts.contains(run.id) {
                note(L("请先到社区核对，避免重复发布。"))
                Link(L("查看社区"),destination:SharedTool.board)
            } else if let post=draft.preview,post.runID==run.id {
                publish(post)
            } else {
                note(L("只填写愿意公开的内容。不自动附带文件、对话或日志。"))
                Text(L("公开标题")).font(.headline)
                inputField(L("公开标题"),$store.maker.name,limit:72)
                Text(L("用途和虚构示例")).font(.headline)
                inputField(L("用途和虚构示例"),$store.maker.example,limit:800,lines:4)
                Toggle(L("附带已测试的脚本（公开源码）"),isOn:$store.maker.includeCode)
                Toggle(L("我已核对测试结果"),isOn:Binding(get:{confirmedRun==run.id},set:{confirmedRun=$0 ? run.id:nil}))
                fullButton(L("预览分享"),"eye") {
                    attempt {store.maker.preview=try store.makePreview()}
                }.disabled(confirmedRun != run.id || draft.name.isEmpty || draft.example.isEmpty)
            }
        } else {
            note(L("请先试运行当前版本"))
            fullButton(L("导入试用"),"play.fill") {store.maker.preview=nil; go(.test)}
        }
    }
    @ViewBuilder private func publish(_ post:SharedTool) -> some View {
        Text(post.title).font(.headline)
        note("GitHub  /  xravitycapital/Tinymand  /  Show and tell")
        codeBox(post.body,175)
        note(L("公开发布前，请检查个人信息和密钥。"))
        if store.community.browserDrafts.contains(post.runID) {
            note(L("请先到社区核对，避免重复发布。"))
            Link(L("查看社区"),destination:SharedTool.board)
        } else {
            if direct {
                if draft.account.isEmpty {
                    Button(L("连接 GitHub CLI，直接发布")) { connect() }.buttonStyle(.plain).foregroundStyle(Color.sea)
                } else {
                    fullButton(L("公开发布")+" · @"+draft.account,"paperplane.fill") { submit(post) }
                }
            }
        }
        fullButton(L("复制并打开 GitHub"),"safari",primary:draft.account.isEmpty) {
                attempt {
                    guard try store.makePreview()==post else {throw Issue("请先试运行当前版本")}
                    copy(post.body)
                    if NSWorkspace.shared.open(post.browserURL) {
                        store.community.browserDrafts.insert(post.runID)
                        store.maker.message=L("正文已复制，请在 GitHub 粘贴并发布。")
                    } else {store.maker.message=L("请使用浏览器发布。")}
                }
        }
        if draft.sending {ProgressView().controlSize(.small)}
        Button(L("返回")) { store.maker.preview=nil }.buttonStyle(.plain)
    }
    private func connect() {
        guard !draft.sending,direct else { return }
        store.maker.sending=true
        Task { @MainActor in
            defer { store.maker.sending=false }
            do {
                let data=try await Community.send(Community.request())
                store.maker.account=try Community.response(data,viewer:true)
                store.maker.message=""
            } catch { store.maker.message=L("请使用浏览器发布。") }
        }
    }
    private func submit(_ post:SharedTool) {
        guard direct, !draft.sending else { return }
        Task { @MainActor in
            do { _ = try await store.publishMaker(post,transport:Community.send);store.maker.message="" }
            catch {store.maker.account="";store.maker.message=L("请先到社区核对，避免重复发布。")}
        }
    }
}
