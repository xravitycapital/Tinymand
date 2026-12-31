import SwiftUI
import HubCore

enum ToolOrder: String,CaseIterable {
    case normal = "默认排序", oldest = "创建最早", newest = "创建最新", least = "小令使用最少", most = "小令使用最多", recent = "最近用过", name = "名称排序"
}

extension Store {
    func refreshFacts() {
        guard refreshEnabled else { return }
        let snapshot = data.items, memory = memory
        factGeneration += 1
        let generation = factGeneration
        Task {
            let result = await Task.detached(priority:.utility) { ToolFacts.collect(snapshot,memory:memory) }.value
            guard generation == factGeneration else { return }
            if facts != result { facts = result }
            traceIfAllowed()
        }
    }
    func suggestion(_ item:Tool) -> Advice? {
        guard !item.isArchived,item.isScript else { return nil }
        return facts[item.id]?.suggestion(usage:data.usage(item),
            protected:data.pinnedAnywhere(item) || active(item) || isStep(item.id))
    }
    func sortedBefore(_ a:Tool,_ b:Tool) -> Bool {
        let left = facts[a.id], right = facts[b.id]
        let au = data.usage(a), bu = data.usage(b)
        let mode = scope == .recent ? ToolOrder.recent : order
        switch mode {
        case .normal:
            if scope == .modes {
                let leftRank = left?.advice.rawValue ?? 4, rightRank = right?.advice.rawValue ?? 4
                if leftRank != rightRank { return leftRank < rightRank }
            }
            if scope == .cleanup {
                let ar = suggestion(a)?.rawValue ?? 99, br = suggestion(b)?.rawValue ?? 99
                if ar != br { return ar < br }
            }
            if scope == .shelf, a.archivedAt != b.archivedAt { return (a.archivedAt ?? .distantPast) > (b.archivedAt ?? .distantPast) }
            if data.isPinned(a) != data.isPinned(b) { return data.isPinned(a) }
            if a.isService != b.isService { return a.isService }
        case .oldest,.newest:
            if left?.created != right?.created {
                guard let x = left?.created else { return false }
                guard let y = right?.created else { return true }
                return mode == .oldest ? x < y : x > y
            }
        case .most,.least:
            if au.total != bu.total { return mode == .most ? au.total > bu.total : au.total < bu.total }
        case .recent:
            let x = left?.last(au) ?? au.last ?? .distantPast
            let y = right?.last(bu) ?? bu.last ?? .distantPast
            if x != y { return x > y }
        case .name: break
        }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
    func shelve(_ original:Tool) {
        guard var t = data.items.first(where:{ $0.id == original.id }) else { return }
        let restore = t.isArchived
        if !restore {
            guard !active(t), !data.referenced(t) else { alert(L("暂时不能收起"),L("正在运行或被工作流使用，请先保留。")); return }
            if data.pinnedAnywhere(t) && !confirm(L("收起常用按键？"),L("收起后会从遥控器隐藏，恢复时会回到原位。"),L("收起")) { return }
        }
        t.archivedAt = restore ? nil : Date()
        put(t)
        if restore { navigate(.all); selected = t.id }
        else if case .group(let group) = scope, !categories.contains(group) { navigate(.all) }
        tell(restore ? L("已恢复") : L("已收起，可在左侧“整理 → 已收起”中恢复。"))
        refreshFacts()
    }
    func usageDate(_ item:Tool) -> Date? { facts[item.id]?.last(data.usage(item)) ?? data.usage(item).last }
    func mark(_ item:Tool,_ action:HubCore.Action = .start,trial:Bool = false) {
        let now = Date()
        if action == .start {
            runStarts[item.id] = (UUID(),now,trial || currentStep.values.contains(item.id) ? nil : item.makerStamp)
            trackNotification(item)
        }
        data.markUsed(item,action,at:now)
        save()
    }
}
func shortDate(_ date:Date?) -> String {
    guard let date else { return "—" }
    return date.formatted(.verbatim("\(year:.defaultDigits)-\(month:.twoDigits)-\(day:.twoDigits)",timeZone:.current,calendar:.current))
}

struct UsageLine: View {
    @EnvironmentObject var store: Store
    var item: Tool
    var body: some View {
        let created = shortDate(store.facts[item.id]?.created)
        let usage = store.data.usage(item)
        let last = store.usageDate(item)
        let mac = store.facts[item.id]?.systemCount
        let count = usage.total == 0 && mac != nil ? L("Mac 打开 %@ 次",String(mac ?? 0)) : L("小令 %@ 次",String(usage.total))
        let info = [
            L("创建 %@",created),
            count,
            last == nil ? L("暂无记录") : L("最近 %@",shortDate(last))
        ]
        VStack(alignment:.leading,spacing:4) {
            ViewThatFits(in:.horizontal) {
                Text(info.joined(separator:"  ·  ")).fixedSize()
                Text(info.prefix(2).joined(separator:"  ·  ")).fixedSize()
                Text(info[1])
            }.font(.system(size:11.5)).monospacedDigit().foregroundStyle(Color.muted)
            if let hint = store.suggestion(item) {
                HStack(spacing:5) {
                    Image(systemName:"lightbulb").font(.system(size:10))
                    Text(L(hint.title)).font(.system(size:11,weight:.medium))
                }.foregroundStyle(Color.muted)
            }
        }.help(info.joined(separator:"\n") + "\n" + L("使用次数仅统计小令内的操作。"))
    }
}
struct UsageCard: View {
    @EnvironmentObject var store: Store
    var item:Tool
    var body: some View {
        let facts = store.facts[item.id]
        let use = store.data.usage(item)
        VStack(alignment:.leading,spacing:11) {
            if let advice = store.suggestion(item) {
                VStack(alignment:.leading,spacing:5) {
                    Label(L(advice.title),systemImage:"lightbulb").fontWeight(.medium).foregroundStyle(Color.ink)
                    Text(L(advice.explanation)).fixedSize(horizontal:false,vertical:true)
                    if let path = advice == .sameDirectory ? facts?.sameFolder : facts?.redirects,
                       let peer = store.data.items.first(where:{ $0.path == path }) {
                        Button { store.show(peer) } label: {
                            Text(L("查看 %@ ↗",peer.title)).lineLimit(2)
                        }.buttonStyle(.plain).foregroundStyle(Color.link)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).font(.callout).padding(10)
                    .background(Color.white.opacity(0.05),in:RoundedRectangle(cornerRadius:8))
                if !item.isArchived {
                    Button(L("收起此项")) { store.shelve(item) }.disabled(store.active(item) || store.data.referenced(item))
                }
            } else if item.isArchived {
                Text(L("已从日常列表隐藏，原文件和记录仍在。")).font(.callout).foregroundStyle(Color.muted)
            } else if store.active(item) || store.data.referenced(item) {
                Text(L("正在运行或被工作流使用，请先保留。")).font(.callout).foregroundStyle(Color.muted)
            }
            pair(L("创建日期"),shortDate(facts?.created))
            pair(L("小令使用"),L("%@ 次",String(use.total)))
            if let n = facts?.systemCount { pair(L("Mac 记录的打开次数"),L("%@ 次",String(n))) }
            pair(L("最近使用"),store.usageDate(item) == nil ? L("暂无使用记录") : shortDate(store.usageDate(item)))
            DisclosureGroup(L("次数怎么算？")) {
                VStack(alignment:.leading,spacing:8) {
                    pair(L("启动或运行"),String(use.starts))
                    pair(L("关闭或暂停"),String(use.stops))
                    pair(L("最近在小令使用"),shortDate(use.last))
                    if let system = facts?.systemDate { pair(L("Mac 上次打开"),shortDate(system)) }
                    Text(L("次数只计算小令发出的操作，失败也可能计入。刷新状态不计次。旧版只按保留的历史补记。最近使用会参考 Mac 的打开日期，两个来源不相加。"))
                        .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                }.padding(.top,8)
            }.font(.callout)
        }
    }
    private func pair(_ a:String,_ b:String) -> some View {
        HStack { Text(a).foregroundStyle(Color.muted); Spacer(); Text(b).monospacedDigit() }.font(.callout)
    }
}
struct NamesPanel: View {
    @EnvironmentObject var store:Store
    @State private var edits:[UUID:String] = [:]
    @State private var originals:[UUID:String] = [:]
    var rows:[Tool] {
        store.data.items.filter { $0.isScript && !$0.isArchived }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("统一名称")).font(.title2.bold())
            Text(L("建议用“项目 · 用途”命名。右侧可直接修改，只改显示名，原文件、按键短名和对话都保留。"))
                .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack { Text(L("原文件名")).frame(width:250,alignment:.leading); Text(L("显示名称")) }.font(.headline)
            ScrollView {
                LazyVStack(spacing:9) {
                    ForEach(rows) { t in
                        HStack {
                            VStack(alignment:.leading,spacing:3) {
                                Text(URL(fileURLWithPath:t.path).lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Text(t.folderName).lineLimit(1).font(.caption).foregroundStyle(Color.muted)
                            }.frame(width:250,alignment:.leading).help(t.path)
                            TextField(t.title,text:Binding(get:{edits[t.id] ?? t.title},set:{edits[t.id]=$0})).textFieldStyle(.roundedBorder)
                            SmallButton(icon:"arrow.uturn.backward",name:L("还原此项")) { edits[t.id] = t.formerTitle ?? t.title }
                        }.disabled(store.busy(t))
                    }
                }
            }
            Rule()
            HStack {
                Button(L("整理格式")) {
                    var sample = rows
                    for i in sample.indices { sample[i].title = edits[sample[i].id] ?? sample[i].title }
                    edits.merge(DisplayNames.suggestions(sample)) { _,new in new }
                }
                Button(L("撤销修改")) { edits = originals }
                Spacer()
                Button(L("取消")) { store.sheet = nil }.buttonStyle(ActionStyle(primary:false)).keyboardShortcut(.cancelAction)
                Button(L("保存名称")) { apply() }.buttonStyle(ActionStyle())
            }
        }.padding(24).frame(width:670,height:560).onAppear {
            originals = Dictionary(uniqueKeysWithValues:rows.map { ($0.id,$0.title) })
            edits = originals
        }
    }
    func apply() {
        var updated = store.data
        for i in updated.items.indices {
            let t = updated.items[i]
            guard let raw = edits[t.id],raw != t.title else { continue }
            let clean = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !clean.isEmpty,clean.count <= 120,!clean.contains("\n") else { store.alert(L("请检查名称"),t.title);return }
            guard !store.busy(t), originals[t.id] == t.title else { store.alert(L("暂时不能修改"),t.title);return }
            updated.items[i].formerTitle = t.formerTitle ?? t.title
            updated.items[i].title = clean
        }
        let old = store.data
        store.data = updated
        guard store.save() else { store.data = old; return }
        store.sheet = nil
        store.tell(L("名称已更新"))
    }
}
