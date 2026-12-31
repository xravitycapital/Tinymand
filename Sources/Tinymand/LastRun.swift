import SwiftUI
import HubCore

extension Store {
    /// Stop confirmations and health probes never replace the last start.
    func lastStart(_ id:UUID) -> HubCore.Record? {
        once("lastStart") {
            Dictionary(data.history.filter { $0.action == .start }.map { ($0.tool,$0) },uniquingKeysWith:{ first,_ in first })
        }[id]
    }
}

extension RunFile.State {
    var color:Color {
        if verified { return .runOK }
        return self == .missing || self == .replaced ? .sea : .muted
    }
}
extension Color {
    static let runOK = Color(red:0.52,green:0.84,blue:0.77)
}

extension HubCore.Record.Outcome {
    var symbol:String {
        switch self {
        case .success: "checkmark"
        case .failure: "xmark"
        case .cancelled: "nosign"
        case .opened: "arrow.up.forward"
        case .unknown: "questionmark"
        }
    }
    var color:Color {
        switch self {
        case .success, .opened: .runOK
        case .failure: .warn
        default: .muted
        }
    }
}

enum RunTime {
    static func brief(_ date:Date, now:Date = Date()) -> String {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.day,.month,.year,.hour,.minute],from:date)
        let time = String(format:"%02d:%02d",c.hour ?? 0,c.minute ?? 0)
        if calendar.isDate(date,inSameDayAs:now) { return L("今天") + " " + time }
        if calendar.component(.year,from:now) != c.year { return shortDate(date) }
        return String(format:"%02d/%02d ",c.month ?? 0,c.day ?? 0) + time
    }
    static func exact(_ date:Date) -> String {
        date.formatted(.verbatim("\(year:.defaultDigits)-\(month:.twoDigits)-\(day:.twoDigits) \(hour:.twoDigits(clock:.twentyFourHour,hourCycle:.zeroBased)):\(minute:.twoDigits):\(second:.twoDigits)",timeZone:.current,calendar:Calendar(identifier:.gregorian)))
    }
}

/// One display value for the key, tooltip, accessibility label and history.
struct RunSummary {
    let record:HubCore.Record
    let state:RunFile.State?
    let file:ResultLocation?
    init(_ record:HubCore.Record, item:Tool?) {
        self.record = record
        let verified = record.outputState(for:item)
        state = record.action == .start && (record.runFile != nil ||
            (item?.isService == false && item?.resultLocation != nil)) ? verified.state : nil
        file = verified.file
    }
    var heading:String {
        [L("上次运行"),RunTime.exact(record.began),L(record.outcome.rawValue)].joined(separator:" · ")
    }
    var details:String {
        var parts = [L("运行编号") + " " + record.number]
        if let state { parts.append(L(state.key)) }
        if let name = record.runFile?.name { parts.append(name) }
        if let date = record.runFile?.modified { parts.append(L("文件时间") + " " + RunTime.exact(date)) }
        return parts.joined(separator:" · ")
    }
    var spoken:String { heading + "\n" + details }
}

struct RunDetails:View {
    @EnvironmentObject var store:Store
    let summary:RunSummary
    var withHeading = false
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            if withHeading {
                HStack(spacing:5) {
                    Text(L("上次运行"))
                    Spacer(minLength:4)
                    Label(L(summary.record.outcome.rawValue),systemImage:summary.record.outcome.symbol)
                        .foregroundStyle(summary.record.outcome.color)
                }.font(.system(size:12,weight:.medium))
                Text(RunTime.exact(summary.record.began)).monospacedDigit()
            }
            if let state = summary.state {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(L(state.key)).foregroundStyle(state.color).fontWeight(.medium)
                    if let name = summary.record.runFile?.name {
                        Text(verbatim:name).lineLimit(1).truncationMode(.middle).help(name)
                    }
                }
                if let time = summary.record.runFile?.modified {
                    Text(L("文件时间") + " · " + RunTime.exact(time)).monospacedDigit()
                }
            }
            HStack {
                Text(L("运行编号") + " " + summary.record.number).help(summary.record.id.uuidString)
                if let target = summary.file, let item = store.currentRecord(summary.record.tool), !store.pending(item) {
                    Spacer(minLength:4)
                    Button(target.button) { store.revealRecorded(summary.record) }.buttonStyle(.plain).foregroundStyle(Color.link)
                }
            }
        }.textSelection(.enabled).font(.system(size:11.5)).foregroundStyle(Color.muted)
            .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
    }
}
