import XCTest
@testable import HubCore

/// Requests in everyday words, against made-up tools and a fixed Thursday.
final class AskTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(identifier:"Asia/Shanghai")!; return c }
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { calendar.date(from:DateComponents(year:y,month:m,day:d,hour:h))! }
    private var now: Date { day(2026,12,24) }
    private func ask(_ text: String) -> Ask { Ask(text,now:now,calendar:calendar) }
    private func tool(_ title: String, _ note: String, made: Date, by source: String = "", ask: String? = nil) -> Tool {
        var t = Tool(path:"/x/\(UUID().uuidString)/run.command",title:title,category:"其他")
        t.note = note; t.added = made
        if !source.isEmpty { t.background = [t.path:Background(source:source,thread:"t",title:"",ask:ask,date:made,evidence:.created)] }
        return t
    }
    private lazy var tools = [
        tool("票据归档","把发票按月份放好",made:day(2026,12,16),by:"Codex"), tool("资料同步","拷到移动硬盘",made:day(2026,12,16),by:"Claude"),
        tool("发票旧版","整理发票",made:day(2026,10,3),by:"Claude"), tool("导航页","打开常用网址",made:day(2026,12,23),by:"Claude")
    ]
    private func found(_ text: String, _ known: Ask.Known = .init()) -> (names:[String],loose:Bool) {
        let a = ask(text).answer(tools,known); return (a.items.map(\.title),a.loose)
    }
    func testTimePhrases() {
        let cases: [(String,Date,Date)] = [
            ("昨天做的",day(2026,12,23),day(2026,12,22)), ("前天",day(2026,12,22),day(2026,12,23)), ("上周做的",day(2026,12,16),day(2026,12,22)),
            ("上周五",day(2026,12,18),day(2026,12,17)), ("上个月",day(2026,11,9),day(2026,12,1)), ("10月做的",day(2026,10,3),day(2026,11,1)),
            ("三天前",day(2026,12,21),day(2026,12,24)), ("两周前",day(2026,12,10),day(2026,12,23)), ("last week",day(2026,12,16),day(2026,12,22)),
            ("yesterday",day(2026,12,23),day(2026,12,24)), ("今年",day(2026,1,2),day(2025,12,31))
        ]
        for (text,inside,outside) in cases {
            guard let period = ask(text).period else { XCTFail(text); continue }
            XCTAssertTrue(period.contains(inside),text); XCTAssertFalse(period.contains(outside),text)
        }
        XCTAssertNil(ask("整理报告").period)
    }
    func testSentenceFindsTheToolInOtherWords() {
        XCTAssertEqual(found("上周做的那个整理发票的").names,["票据归档"])
        XCTAssertFalse(found("上周做的那个整理发票的").loose)
        XCTAssertEqual(found("帮我找一下备份用的脚本").names,["资料同步"])
        XCTAssertEqual(Set(found("Claude 做的").names),["资料同步","发票旧版","导航页"])
        XCTAssertEqual(found("Claude 昨天做的").names,["导航页"])
    }
    func testStatesComeFromWhatIsKnown() {
        let id = tools[1].id
        XCTAssertEqual(found("正在运行的",Ask.Known(running:[id])).names,["资料同步"])
        XCTAssertEqual(found("上次失败的那个",Ask.Known(failed:[id])).names,["资料同步"])
    }
    func testNearMissIsMarkedAndNonsenseFindsNothing() {
        let near = found("昨天做的发票工具")
        XCTAssertTrue(near.loose); XCTAssertTrue(near.names.contains("票据归档"))
        XCTAssertTrue(found("潜水艇驾驶").names.isEmpty)
        XCTAssertTrue(found("帮我找那个").names.isEmpty)
    }
    func testLoneCharactersDoNotMatchEverything() {
        XCTAssertFalse(ask("查上周的发票").words.contains("查"))
    }
}
