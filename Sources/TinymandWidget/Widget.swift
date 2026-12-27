import HubCore
import SwiftUI
import WidgetKit

/// The first keys of the pad on the desktop. A press opens that key in Tinymand. It never runs anything by itself.
struct Entry: TimelineEntry { let date: Date; let shelf: Shelf }
struct Provider: TimelineProvider {
    /// The extension is sandboxed, so its own home is elsewhere. It may read this one file and nothing else.
    static var file: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString:$0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath:home).appendingPathComponent("Library/Application Support/TapRow/" + Shelf.file)
    }
    private func now() -> Entry {
        let shelf = (try? Data(contentsOf:Self.file)).flatMap { try? JSONDecoder().decode(Shelf.self,from:$0) }
        if let shelf, !shelf.keys.isEmpty { return Entry(date:Date(),shelf:shelf) }
        return Entry(date:Date(),shelf:Shelf(keys:[],hint:String(localized:"打开小令，放上常用按键")))
    }
    func placeholder(in context: Context) -> Entry { Entry(date:Date(),shelf:.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let entry = now()
        completion(context.isPreview && entry.shelf.keys.isEmpty ? placeholder(in:context) : entry)
    }
    /// Tinymand asks for an update when the keys change, so nothing is scheduled.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) { completion(Timeline(entries:[now()],policy:.never)) }
}
extension Shelf {
    static let sample = Shelf(keys:["globe","chart.line.uptrend.xyaxis","arrow.triangle.2.circlepath","cpu","graduationcap","quote.opening"]
        .map { Key(id:UUID(),title:String(localized:"小令"),symbol:$0) },hint:"")
}
struct PadWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"pad",provider:Provider()) { entry in
            KeysView(shelf:entry.shelf).containerBackground(for:.widget) { Color(.sRGB,red:0.11,green:0.11,blue:0.118) }
        }.configurationDisplayName("小令").description("常用按键").supportedFamilies([.systemSmall,.systemMedium])
    }
}
@main struct TinymandWidgets: WidgetBundle { var body: some Widget { PadWidget() } }
