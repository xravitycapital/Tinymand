import SwiftUI
import HubCore

struct Detail: View {
    @EnvironmentObject var store: Store
    var item: Tool
    var body: some View {
        let running = store.busy(item)
        let pending = store.pending(item)
        VStack(spacing:0) {
            HStack(spacing:5) {
                Spacer()
                SmallButton(icon:store.data.isPinned(item) ? "star.fill" : "star",name:store.data.isPinned(item) ? L("移出常用") : L("加入常用"),
                            tint:store.data.isPinned(item) ? .sea : .muted) { store.toggle(item) }
                Button(L("编辑")) { store.sheet = .edit(item) }.buttonStyle(.plain).foregroundStyle(Color.muted)
                    .padding(.horizontal,6).disabled(running)
                SmallButton(icon:"square.and.arrow.up",name:L("只分享这个工具")) { store.present(.exportKit(item.id)) }.disabled(item.isArchived)
                SmallButton(icon:"trash",name:L("移除或删除…")) {store.remove(item)}
                Menu {
                    if !item.isWorkflow { Button(L("在访达中显示")) { reveal(item.path) } }
                    Button(item.isScript ? L("查看文件内容") : L("查看目标")) { store.review(item) }
                    if !item.isWorkflow { Button(L("复制路径")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.path,forType:.string) } }
                    Button(item.isArchived ? L("恢复显示") : L("收起此项")) { store.shelve(item) }
                        .disabled(!item.isArchived && (store.active(item) || store.data.referenced(item)))
                    if !item.approved.isEmpty {
                        Button(L("取消确认，下次再问我")) { var t = item; t.approved = [:]; store.put(t); store.check() }.disabled(running)
                    }
                } label: { Image(systemName:"ellipsis").font(.system(size:14)).frame(width:24,height:28) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.muted).help(L("更多操作"))
            }.padding(.horizontal,17).padding(.top,33).padding(.bottom,4)
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    VStack(alignment:.leading,spacing:9) {
                        Glyph(item:item,size:46,on:store.live(item).active)
                        Text(item.title).font(.system(size:19,weight:.semibold)).textSelection(.enabled).padding(.top,2)
                        if ![.idle,.success].contains(store.live(item)) { Indicator(value:store.live(item)) }
                        if item.isImportedCopy {
                            Label(store.sourceLabel(item),systemImage:"shippingbox").foregroundStyle(Color.muted).font(.callout)
                        }
                        Text(L(item.category) + (item.note.isEmpty ? "" : " · " + item.note)).font(.system(size:13)).foregroundStyle(Color.muted).lineSpacing(3)
                            .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
                    primary(running:running)
                    if store.canOfferClose(item) {
                        Button { store.closeWeb(item) } label: {
                            Label(store.webCloseTitle(item),systemImage:"stop.circle").frame(maxWidth:.infinity)
                        }.buttonStyle(ActionStyle(primary:false))
                    }
                    let summary = store.lastStart(item.id).map { RunSummary($0,item:item) }
                    if let summary, !running {
                        RunDetails(summary:summary,withHeading:true)
                            .padding(11).background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                    }
                    if MakerCandidate.eligible(item) && !running {
                        Button { store.makeTool(item) } label: {
                            Label(L("分享社区"),systemImage:"person.2").frame(maxWidth:.infinity)
                        }.buttonStyle(ActionStyle(primary:false,height:30))
                    }
                    if item.isScript { RunChecks(item:item) }
                    if let location = item.resultLocation, !item.isService, !pending, summary?.file != location {
                        VStack(alignment:.leading,spacing:5) {
                            Text(L("结果位置")).font(.callout.weight(.medium))
                            Text(compactPath(location.path)).font(.caption).lineLimit(2).truncationMode(.middle)
                                .textSelection(.enabled).foregroundStyle(Color.muted)
                            if location.available {
                                Button(location.button) { store.revealResult(item.id,location) }
                                    .buttonStyle(.plain).foregroundStyle(Color.link)
                            } else { Text(L("找不到结果，请检查结果位置。")).font(.caption).foregroundStyle(Color.muted) }
                        }
                    }
                    if item.isService && !store.notice.isEmpty {
                        Text(store.notice).font(.callout).foregroundStyle(Color.muted)
                    }
                    if store.changed.contains(item.id) && store.control(item) != .diagnose {
                        if let prior = item.approvedSignals,let report = store.facts[item.id]?.readiness {
                            let new = report.risks.subtracting(prior).sorted().map { L($0) }
                            if !new.isEmpty { Text(L("新增提示：%@",new.joined(separator:" · "))).foregroundStyle(Color.warn) }
                        }
                        Text(L("文件内容变了，需要你重新确认一次。")).font(.callout).foregroundStyle(Color.muted)
                    } else if pending && store.control(item) != .diagnose && !item.isArchived && !store.active(item) {
                        Text(L("第一次用要先看一眼文件。确认不会运行它。")).font(.callout).foregroundStyle(Color.muted)
                    }
                    if item.mode == .terminal && item.stopIdentity == nil && running {
                        Text(L("交给终端后，请在终端查看输出或按 Ctrl+C 中断。")).font(.callout).foregroundStyle(Color.muted)
                    }
                    if item.isScript {
                        Rule()
                        part(L("怎么来的")) { StoryCard(item:item,path:item.path,clues:store.facts[item.id]?.clues ?? [],place:store.facts[item.id]?.place) }
                    }
                    if suggestsMode { Rule(); ModeTip(item:item) }
                    if item.isWorkflow { steps(running:running) }
                    if !item.isArchived && !store.data.isPinned(item) {
                        Button { store.toggle(item) } label: {
                            Label(L("放到遥控器"),systemImage:"plus.circle").frame(maxWidth:.infinity)
                        }.buttonStyle(.plain).foregroundStyle(Color.link)
                    }
                    let entries = store.data.history.filter { $0.tool == item.id }
                    let usage = item.isArchived || store.suggestion(item) != nil
                    let modes = item.isScript && !item.isArchived && !suggestsMode
                    let watched = item.isService && (item.port != nil || item.monitorConfig != nil)
                    let broken = store.live(item) == .degraded
                    // Shown right away only when it explains something. Otherwise it waits under one title.
                    if modes && store.scope == .modes { Rule(); ModeTip(item:item) }
                    if usage { UsageCard(item:item) }
                    if watched && broken { monitoring }
                    if let last = entries.first, last.failed {
                        VStack(alignment:.leading,spacing:11) {
                            RecordView(record:last,showTitle:false,showEvidence:false)
                            if store.fixable(last) { Button(L("交给助手修")) { store.askForHelp(last) }.buttonStyle(ActionStyle(primary:false,height:30)) }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(13).background(Color.white.opacity(0.05),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                    }
                    Rule()
                    Fold(L("更多信息")) {
                        VStack(alignment:.leading,spacing:20) {
                            if modes && store.scope != .modes { part(L("运行方式")) { ModeTip(item:item) } }
                            if !usage { part(L("使用情况")) { UsageCard(item:item) } }
                            if !item.isWorkflow {
                                part(L("文件与来源")) {
                                    property(L("分类"),L(item.category))
                                    location(item.stopPath == nil ? L("文件位置") : L("启动脚本"), item.path)
                                    if let stop = item.stopPath { location(item.stopName == "暂停" ? L("暂停") : L("停止脚本"),stop) }
                                }
                            }
                            if watched && !broken { part(L("服务检测详情")) { monitoring } }
                            part(L("最近运行")) {
                                if entries.isEmpty { Text(L("暂无运行记录")).foregroundStyle(Color.muted).font(.system(size:12)) }
                                ForEach(entries.prefix(4)) { record in RecordView(record:record,showTitle:false) }
                                Button(L("全部历史")) { store.sheet = .history }.buttonStyle(.plain).foregroundStyle(Color.link).font(.callout)
                            }
                        }
                    }
                }.padding(.horizontal,22).padding(.bottom,24)
            }
        }.background(Color.canvas.ignoresSafeArea())
    }
    /// A mode change worth offering now. Everything else stays under “运行方式”.
    private var suggestsMode: Bool {
        guard item.isScript, !item.isArchived, item.mode == .terminal, !store.active(item) else { return false }
        return [.canRunQuietly,.inputForm].contains(store.facts[item.id]?.advice)
    }
    @ViewBuilder private func primary(running: Bool) -> some View {
        if item.isArchived {
            Button { store.shelve(item) } label: { Text(L("恢复显示")).frame(maxWidth:.infinity) }.buttonStyle(ActionStyle(height:40))
        } else if store.terminals[item.id] != nil && !item.isService {
            Label(L("请在终端查看或中断"),systemImage:"terminal").frame(maxWidth:.infinity)
        } else if running || store.active(item) || store.offersBoth(item) {
            LiveAction(item:item).frame(height:42).clipShape(RoundedRectangle(cornerRadius:8))
        } else {
            let shown = store.control(item)
            let first = store.shouldReview(item,intent:shown)
            Button { store.pressShown(item,intent:shown,reviewOnly:first) } label: {
                Label(store.actionTitle(item),systemImage:first ? "hand.tap" : shown == .run ? item.runIcon : shown.icon).frame(maxWidth:.infinity)
            }.buttonStyle(ActionStyle(height:42)).disabled(shown == .wait)
        }
    }
    @ViewBuilder private func steps(running: Bool) -> some View {
        VStack(alignment:.leading,spacing:10) {
            ForEach(Array((item.action?.steps ?? []).enumerated()),id:\.offset) { index,id in
                let step = store.data.items.first(where:{ $0.id == id })
                HStack(spacing:9) {
                    Text("\(index+1)").monospacedDigit().foregroundStyle(Color.muted)
                    Text(step?.title ?? L("步骤缺失")).lineLimit(1)
                    Spacer()
                    if store.currentStep[item.id] == id { Text(L("执行中")).foregroundStyle(Color.live).font(.callout) }
                    else if let step, store.pending(step) {
                        Button(L("先确认")) { store.review(step) }.buttonStyle(.plain).foregroundStyle(Color.link).font(.callout)
                    }
                }
            }
            Button(L("编辑步骤…")) { store.sheet = .flow(item) }.buttonStyle(.plain).foregroundStyle(Color.link).disabled(running)
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading).background(Color.hoverFill.opacity(0.45),in:RoundedRectangle(cornerRadius:9))
    }
    @ViewBuilder private var monitoring: some View {
        VStack(alignment:.leading,spacing:12) {
            if let port = item.port {
                property(L("本地端口"),"\(String(port)) · " + (!store.probed.contains(item.id) ? L("确认后检测") : store.observations[item.id]?.listening == true ? L("可连接") : L("未监听")))
            }
            if let label = item.monitorConfig?.label {
                Text("launchd · " + label).textSelection(.enabled)
                if let job = store.observations[item.id]?.job {
                    property(L("进程"),job == .running ? L("运行中") : job == .missing ? L("未加载") : job == .waiting ? L("等待中") : L("状态未知"))
                }
            }
            if let route = item.monitorConfig?.httpPath {
                property("HTTP " + route,store.observations[item.id]?.status.map(String.init) ?? "—")
            }
            if item.port != nil {
                Text(L("打开遥控器或管理中心时检查一次，平时不检查。可连接表示有服务在监听，不能确认具体是哪个程序。")).font(.caption).foregroundStyle(Color.muted)
            }
        }
    }
    private func part<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:11) {
            Text(title).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.muted)
            content()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func property(_ key: String, _ value: String) -> some View {
        HStack { Text(key).foregroundStyle(Color.muted); Spacer(); Text(value).lineLimit(2) }
    }
    func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)]) }
    func location(_ name: String, _ path: String) -> some View {
        FileDetails(item:item,name:name,path:path)
    }
}
struct RecordView: View {
    @EnvironmentObject var store:Store
    var record: HubCore.Record
    var showTitle: Bool
    var showEvidence = true
    @State private var expanded = false
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            if showTitle { Text(record.title).fontWeight(.medium) }
            let row = HStack(spacing:6) {
                if !record.output.isEmpty { Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.caption2) }
                Text((record.action == .stop ? L("停止 · ") : "") + L(record.result)).foregroundStyle(record.failed ? Color.warn : .ink)
                Spacer()
                Text(RunTime.exact(record.began)).foregroundStyle(Color.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.76)
            }.font(.system(size:12)).contentShape(Rectangle())
            if record.output.isEmpty { row }
            else { Button { expanded.toggle() } label: { row }.buttonStyle(.plain) }
            if showEvidence && record.action == .start {
                RunDetails(summary:RunSummary(record,item:store.currentRecord(record.tool)))
            }
            if expanded && !record.output.isEmpty {
                Text(record.output).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(10).background(Color.quiet,in:RoundedRectangle(cornerRadius:7))
            }
        }
    }
}
struct History: View {
    @EnvironmentObject var store: Store
    @State private var query=""
    @State private var failures=false
    private var filtered:[HubCore.Record] {
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return store.data.history.filter { entry in
            (!failures || entry.failed) && (term.isEmpty || entry.title.localizedStandardContains(term)
                || entry.id.uuidString.localizedStandardContains(term) || L(entry.result).localizedStandardContains(term))
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text(L("运行历史")).font(.title2.bold())
                Spacer()
                Button(L("清空…")) {
                    if store.confirm(L("清空全部历史？"),L("将删除所有已保存的输出和运行记录。"),L("清空")) {
                        store.removalReceipt=nil;store.data.history = []; store.completedResult = nil; store.trouble = nil; store.save()
                    }
                }.disabled(store.data.history.isEmpty)
                Button(L("完成")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            Text(L("保留最近 150 次记录。展开可查看应用内运行的输出，单次最多保留末尾 32 KB。")).foregroundStyle(Color.muted)
            HStack {
                TextField(L("搜索工具"),text:$query).textFieldStyle(.roundedBorder)
                if !query.isEmpty {SmallButton(icon:"xmark.circle.fill",name:L("清除")){query=""}}
                Toggle(L("仅看失败"),isOn:$failures)
                Text(String(filtered.count)).monospacedDigit().foregroundStyle(Color.muted)
            }
            Rule()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:15) {
                    if store.data.history.isEmpty { Text(L("暂无运行记录")).foregroundStyle(Color.muted) }
                    else if filtered.isEmpty { Button(L("清除筛选")) {query="";failures=false} }
                    ForEach(filtered) { record in
                        RecordView(record:record,showTitle:true)
                        Rule()
                    }
                }
            }
        }.padding(26).frame(width:640,height:510)
    }
}
