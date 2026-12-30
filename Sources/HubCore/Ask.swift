import Foundation
import NaturalLanguage

/// Understands a request such as “上周做的那个整理发票的”. Works on this Mac only, from what Tinymand already knows about its tools.
/// To teach it a new word, extend `alike`. To teach it a new condition, add a field and read it in `init`.
public struct Ask: Sendable {
    public enum Moment: Sendable { case made, used, either }
    public enum State: String, Sendable { case running = "正在运行", failed = "上次失败", unused = "没用过", pending = "待确认", frequent = "常用的" }
    /// The time phrase as the user wrote it, and what it means.
    public private(set) var period: Range<Date>?
    public private(set) var phrase: String?
    public private(set) var moment = Moment.either
    public private(set) var source: String?
    public private(set) var state: State?
    public private(set) var words = [String]()
    /// Plain words are answered by the ordinary search. This is for requests that need more.
    public var isPlain: Bool { period == nil && source == nil && state == nil && words.count < 2 }

    public init(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        var rest = " " + text.lowercased().precomposedStringWithCompatibilityMapping + " "
        func take(_ pattern: Pattern) -> [String]? {
            guard let hit = pattern.match(rest), let whole = Range(hit.range,in:rest) else { return nil }
            let groups = (0..<hit.numberOfRanges).map { Range(hit.range(at:$0),in:rest).map { String(rest[$0]) } ?? "" }
            rest.replaceSubrange(whole,with:" ")
            return groups
        }
        for (pattern,rule) in Self.times {
            guard let found = take(pattern) else { continue }
            var week = calendar; week.firstWeekday = 2
            if let range = rule(found,now,week) { period = range; phrase = found[0].trimmingCharacters(in:.whitespaces); break }
        }
        for (pattern,value) in Self.states { if take(pattern) != nil { state = value; break } }
        if let found = take(Self.sources) { source = found[1] }
        if take(Self.used) != nil { moment = .used } else if take(Self.made) != nil { moment = .made }
        let tokens = NLTokenizer(unit:.word); tokens.string = rest
        if rest.contains(where:{ $0 >= "\u{4e00}" && $0 <= "\u{9fff}" }) { tokens.setLanguage(.simplifiedChinese) }
        for range in tokens.tokens(for:rest.startIndex..<rest.endIndex) {
            let word = String(rest[range])
            if !Self.filler.contains(word), !words.contains(word) { words.append(word) }
        }
        // A lone character left over from a sentence matches far too much, so it only counts when there is nothing else.
        let solid = words.filter { $0.count > 1 || !($0.first! >= "\u{4e00}" && $0.first! <= "\u{9fff}") }
        if !solid.isEmpty || period != nil || source != nil || state != nil { words = solid }
    }

    public struct Answer: Sendable {
        public var items: [Tool]
        /// Nothing fits everything that was asked. These come closest.
        public var loose: Bool
    }
    public struct Known: Sendable {
        public var facts: [UUID:ToolFacts]
        public var usage: [UUID:Usage]
        public var running: Set<UUID>, failed: Set<UUID>, pending: Set<UUID>
        public init(facts: [UUID:ToolFacts] = [:], usage: [UUID:Usage] = [:], running: Set<UUID> = [], failed: Set<UUID> = [], pending: Set<UUID> = []) {
            self.facts = facts; self.usage = usage; self.running = running; self.failed = failed; self.pending = pending
        }
    }
    public func answer(_ items: [Tool], _ known: Known, limit: Int = 12) -> Answer {
        // Nothing was understood, so nothing is offered.
        if words.isEmpty && period == nil && source == nil && state == nil { return Answer(items:[],loose:true) }
        let scored = items.map { item -> (item:Tool,fits:Bool,cover:Double,score:Double) in
            let (cover,score) = match(item,known.facts[item.id])
            return (item,meets(item,known),cover,score)
        }
        func ranked(_ a: (item:Tool,fits:Bool,cover:Double,score:Double), _ b: (item:Tool,fits:Bool,cover:Double,score:Double)) -> Bool {
            if a.fits != b.fits { return a.fits }
            if abs(a.score-b.score) > 0.01 { return a.score > b.score }
            let ua = known.usage[a.item.id]?.total ?? 0, ub = known.usage[b.item.id]?.total ?? 0
            if ua != ub { return ua > ub }
            return a.item.title.localizedStandardCompare(b.item.title) == .orderedAscending
        }
        let full = scored.filter { $0.fits && $0.cover > 0.99 }.sorted(by:ranked)
        if !full.isEmpty { return Answer(items:full.prefix(limit).map(\.item),loose:false) }
        // Half of a wish is a hint, not an answer, so it is marked as such.
        let near = scored.filter { words.isEmpty ? false : $0.cover >= ($0.fits ? 0.34 : 0.5) }.sorted(by:ranked)
        return Answer(items:near.prefix(4).map(\.item),loose:true)
    }
    private func meets(_ item: Tool, _ known: Known) -> Bool {
        if let period {
            let facts = known.facts[item.id], usage = known.usage[item.id]
            let made = [item.background?[item.path]?.date,facts?.created ?? item.added].compactMap { $0 }.contains(where:period.contains)
            let last = facts?.last(usage ?? Usage()) ?? usage?.last
            let used = last.map(period.contains) ?? false
            guard moment == .made ? made : moment == .used ? used : made || used else { return false }
        }
        if let source {
            let names = item.files.flatMap { [item.background?[$0]?.source,item.origins?[$0]?.client.rawValue] }.compactMap { $0?.lowercased() }
            guard names.contains(where:{ $0.hasPrefix(source) }) else { return false }
        }
        switch state {
        case .running: return known.running.contains(item.id)
        case .failed: return known.failed.contains(item.id)
        case .pending: return known.pending.contains(item.id)
        case .unused: return known.usage[item.id]?.total ?? 0 == 0 && known.facts[item.id]?.systemCount ?? 0 == 0
        case .frequent: return item.favorite || known.usage[item.id]?.total ?? 0 > 0
        case nil: return true
        }
    }
    /// How much of the request a tool answers, and how strongly.
    private func match(_ item: Tool, _ facts: ToolFacts?) -> (Double,Double) {
        guard !words.isEmpty else { return (1,0) }
        let past = item.files.compactMap { item.background?[$0] }.filter(\.found)
        let fields: [(Double,String)] = [
            (5,[item.title,item.keyTitle ?? "",item.formerTitle ?? ""].joined(separator:" ")),
            (4,item.note), (3,past.map { ($0.told ?? "") + " " + ($0.ask ?? "") }.joined(separator:" ")),
            (2,past.map(\.title).joined(separator:" ") + " " + item.files.compactMap { item.origins?[$0]?.title }.joined(separator:" ")),
            (2,(facts?.clues ?? []).map { $0.kind.rawValue + " " + ($0.value ?? "") }.joined(separator:" ")),
            (2,item.category), (1.5,item.files.joined(separator:" "))
        ].map { ($0.0,$0.1.lowercased().precomposedStringWithCompatibilityMapping) }
        var covered = 0.0, score = 0.0
        for word in words {
            var best = 0.0
            for (weight,text) in fields where !text.isEmpty {
                if text.contains(word) { best = max(best,weight) }
                else if Self.related(word).contains(where:text.contains) { best = max(best,weight*0.6) }
            }
            if best > 0 { covered += 1; score += best }
        }
        return (covered/Double(words.count),score/Double(words.count))
    }

    // MARK: What it understands
    private static func related(_ word: String) -> [String] {
        alike.filter { $0.contains { $0 == word || (word.count > 1 && $0.count > 1 && ($0.hasPrefix(word) || word.hasPrefix($0))) } }.flatMap { $0 }
    }
    /// Different words people use for the same thing.
    private static let alike: [[String]] = [
        ["发票","票据","报销","账单","invoice","receipt","bill"], ["整理","归类","分类","归档","收拾","organize","organise","tidy","sort"],
        ["备份","同步","拷贝","复制","copy","sync","backup","rsync"], ["下载","抓取","采集","爬","download","fetch","crawl","scrape"],
        ["周报","报告","汇报","总结","简报","日报","report","summary","digest"], ["网络","网速","掉线","断网","联网","wifi","wi-fi","vpn","network","ping","speed"],
        ["模型","大模型","ai","qwen","ollama","llama","llm","model"], ["网页","网站","页面","浏览器","web","site","page","browser","html"],
        ["论文","文献","paper","zotero","literature"], ["课程","上课","课件","教学","课堂","course","class","lesson","teaching"],
        ["图片","照片","截图","图像","image","photo","picture","screenshot"], ["视频","录像","video","movie","mp4"],
        ["声音","音频","录音","语音","audio","voice","speech"], ["表格","excel","xlsx","csv","spreadsheet","sheet"],
        ["翻译","译","translate","translation"], ["清理","删除","清空","释放","clean","cleanup","delete","remove"],
        ["安装","更新","升级","install","update","upgrade"], ["启动","打开","开启","运行","start","open","launch","run"],
        ["关闭","停止","暂停","退出","stop","close","quit","pause"], ["服务","后台","server","service"],
        ["工作台","面板","仪表盘","控制台","dashboard","workbench","console"], ["日程","日历","提醒","calendar","reminder","schedule"],
        ["邮件","邮箱","mail","email"], ["笔记","备忘","note","notes","memo"], ["股票","投资","行情","stock","invest","market"],
        ["项目","工程","project"], ["文件夹","目录","folder","directory"], ["对话","聊天","chat","conversation"], ["磁盘","硬盘","空间","disk","drive","storage"]
    ]
    private static let filler: Set<String> = ["上次","上回","的","了","是","我","你","他","它","帮","帮我","找","找找","找到","想","要","想要","那个","这个","哪个","那","这","个","一个","那种",
        "工具","脚本","文件","小工具","程序","东西","command","能","可以","会","用来","用于","用","来","去","把","给","让","请","吗","呢","啊","吧","什么","啥","叫","有","有个","有没有",
        "在","里","上","下","和","跟","与","或","还","就","都","过","着","得","地","时候","时","候","之前","以前","做","弄","写","一下","下来","出来","那些","这些","所有","全部","哪些",
        "the","a","an","that","this","those","these","which","one","ones","my","me","i","it","its","for","of","to","from","with","by","in","on","at","and","or","is","was","were","did",
        "tool","tools","script","scripts","file","thing","find","show","all","some","where","what","please","can","could","do","does","used","use","for","about","s"]
    private static let sources = Pattern(#"(codex|claude|cursor|opencode|deepseek harness|deepseek)"#)
    private static let used = Pattern(#"用过|使用过|运行过|打开过|跑过|点过|用的|用到|\b(?:used|ran|opened|launched)\b"#)
    private static let made = Pattern(#"[做写建弄搞]的|[做写建弄搞]过|[做写建弄搞]出|生成的|创建的|新建的|添加的|\b(?:made|created|wrote|written|built|added)\b"#)
    private static let states: [(Pattern,State)] = [
        (Pattern(#"从来?没(?:有)?(?:用|打开|运行)过?|没(?:有)?(?:用|打开|运行)过|\b(?:never used|unused)\b"#),.unused),
        (Pattern(#"失败的?|报错的?|出错的?|没成功的?|坏了的?|\b(?:failed|failing|broken)\b"#),.failed),
        (Pattern(#"正在(?:运行|跑|执行|开着)的?|在(?:运行|跑)的?|开着的?|运行中的?|\brunning\b"#),.running),
        (Pattern(#"(?:没|未|待|还没)确认过?的?|\b(?:unconfirmed|unchecked)\b"#),.pending),
        (Pattern(#"最?常用的?|用得最多的?|经常用的?|\b(?:most used|favou?rites?)\b"#),.frequent)
    ]
    private static let digits: [Character:Int] = ["一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9,"日":7,"天":7]
    private static func number(_ text: String) -> Int? {
        if let n = Int(text) { return n }
        if text == "a" || text == "an" || text == "one" { return 1 }
        if let i = ["two","three","four","five","six"].firstIndex(of:text) { return i + 2 }
        if text == "几" { return 4 }
        guard let ten = text.firstIndex(of:"十") else { return text.count == 1 ? digits[text.first!] : nil }
        let head = text[..<ten].first.flatMap { digits[$0] } ?? 1, tail = text[text.index(after:ten)...].first.flatMap { digits[$0] } ?? 0
        return head*10 + tail
    }
    private typealias Rule = @Sendable ([String],Date,Calendar) -> Range<Date>?
    private static func whole(_ unit: Calendar.Component, _ offset: Int) -> Rule {
        { _,now,calendar in
            guard let day = calendar.date(byAdding:unit,value:offset,to:now), let span = calendar.dateInterval(of:unit,for:day) else { return nil }
            return span.start..<span.end
        }
    }
    private static let weekdays = ["mon":1,"tue":2,"wed":3,"thu":4,"fri":5,"sat":6,"sun":7]
    /// Tried in order, so longer phrases come before the shorter ones inside them.
    private static let times: [(Pattern,Rule)] = [
        (Pattern(#"([0-9]+|[一二两三四五六七八九十几]+|\b(?:an?|one|two|three|four|five|six))\s*(天|日|个?星期|个?礼拜|周|个?月|年|days?|weeks?|months?|years?)\s*(?:之?前|以前|ago)"#),{ found,now,calendar in
            guard let n = number(found[1]) else { return nil }
            let unit: Calendar.Component = found[2].contains("月") || found[2].hasPrefix("month") ? .month : found[2].contains("年") || found[2].hasPrefix("year") ? .year
                : found[2].contains("天") || found[2] == "日" || found[2].hasPrefix("day") ? .day : .weekOfYear
            // “三天前” is rarely exact, so the neighbours count as well.
            guard let middle = calendar.date(byAdding:unit,value:-n,to:now), let day = calendar.dateInterval(of:.day,for:middle) else { return nil }
            let slack = (unit == .day ? (n > 5 ? 2 : 1) : unit == .weekOfYear ? 4 : unit == .month ? 16 : 120) * 86_400.0
            return day.start.addingTimeInterval(-slack)..<min(day.end.addingTimeInterval(slack),now.addingTimeInterval(1))
        }),
        (Pattern(#"(上上?|这|本)?(?:个)?(?:周|星期|礼拜)([一二三四五六日天])"#),{ found,now,calendar in
            guard let day = digits[found[2].first!], let start = calendar.dateInterval(of:.weekOfYear,for:now)?.start else { return nil }
            var back = found[1] == "上上" ? 2 : found[1] == "上" ? 1 : 0
            if found[1].isEmpty, let date = calendar.date(byAdding:.day,value:day-1,to:start), date > now { back = 1 }
            guard let date = calendar.date(byAdding:.day,value:day-1-7*back,to:start), let end = calendar.date(byAdding:.day,value:1,to:date) else { return nil }
            return date..<end
        }),
        (Pattern(#"\b(?:last |on )?(mon|tue|wed|thu|fri|sat|sun)(?:day|sday|nesday|rsday|urday)?\b"#),{ found,now,calendar in
            guard let day = weekdays[found[1]], let start = calendar.dateInterval(of:.weekOfYear,for:now)?.start,
                  var date = calendar.date(byAdding:.day,value:day-1,to:start) else { return nil }
            if date > now || found[0].contains("last") && calendar.isDate(date,inSameDayAs:now) { date = calendar.date(byAdding:.day,value:-7,to:date) ?? date }
            return date..<date.addingTimeInterval(86_400)
        }),
        (Pattern(#"大前天"#),whole(.day,-3)), (Pattern(#"前天|day before yesterday"#),whole(.day,-2)),
        (Pattern(#"昨[天晚日]|\byesterday\b"#),whole(.day,-1)), (Pattern(#"今[天晚早日]|\btoday\b"#),whole(.day,0)),
        (Pattern(#"上上(?:个)?(?:周|星期|礼拜)"#),whole(.weekOfYear,-2)), (Pattern(#"上(?:个|一)?(?:周|星期|礼拜)|\blast week\b"#),whole(.weekOfYear,-1)),
        (Pattern(#"[这本](?:个)?(?:周|星期|礼拜)|\bthis week\b"#),whole(.weekOfYear,0)),
        (Pattern(#"上上个?月"#),whole(.month,-2)), (Pattern(#"上(?:个|一)?月|\blast month\b"#),whole(.month,-1)), (Pattern(#"[这本](?:个)?月|\bthis month\b"#),whole(.month,0)),
        (Pattern(#"去年|\blast year\b"#),whole(.year,-1)), (Pattern(#"今年|\bthis year\b"#),whole(.year,0)),
        (Pattern(#"([0-9]{1,2}|十[一二]?|[一二三四五六七八九])月份?(?![0-9])"#),{ found,now,calendar in
            guard let month = number(found[1]), (1...12).contains(month) else { return nil }
            var parts = calendar.dateComponents([.year],from:now); parts.month = month; parts.day = 1
            guard var date = calendar.date(from:parts) else { return nil }
            if date > now { date = calendar.date(byAdding:.year,value:-1,to:date) ?? date }
            return calendar.dateInterval(of:.month,for:date).map { $0.start..<$0.end }
        }),
        (Pattern(#"刚刚|刚才|刚(?=[做写建弄用])|\bjust now\b"#),{ _,now,_ in now.addingTimeInterval(-86_400)..<now.addingTimeInterval(1) }),
        (Pattern(#"最近|近期|这几天|前几天|\brecent(?:ly)?\b"#),{ _,now,_ in now.addingTimeInterval(-10*86_400)..<now.addingTimeInterval(1) })
    ]
}
