import SwiftUI
import HubCore

/// Neutral greys carry the interface. Gold means one thing: this is running. Besides that only the logo, the
/// star of a pinned tool and the system's own focus ring are gold. Red is kept for something that went wrong.
/// Signs, headings and words tell tools apart, so no kind of tool has a color of its own.
extension Color {
    static let sea = adaptive(0x8A6414,0xE8C07A)
    static let live = sea
    /// A key that is on: a bright card, and dark words on it.
    static let lit = adaptive(0xF7E8C6,0xF2F2F4)
    static let litInk = adaptive(0x1D1D1F,0x1D1D1F)
    static let litMuted = adaptive(0x5C5C61,0x5C5C61)
    static let litGold = adaptive(0x6B4E12,0x6B4E12)
    static let disc = adaptive(0xE8C07A,0xE8C07A)
    static let warn = adaptive(0xB23A2E,0xFF8574)
    static let ink = adaptive(0x1C1C1E,0xF2F2F4)
    static let link = adaptive(0x2C2C30,0xD6D6DB)
    static let muted = adaptive(0x68686E,0xA1A1A6)
    static let quiet = adaptive(0xF5F5F7,0x242426)
    static let canvas = adaptive(0xFFFFFF,0x1C1C1E)
    static let rule = adaptive(0xE4E4E8,0x343437)
    static let hoverFill = adaptive(0xEAEAEE,0x38383B)
    static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name:nil) { appearance in
            let hex = appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat(hex >> 16) / 255,green:CGFloat((hex >> 8) & 255) / 255,
                           blue:CGFloat(hex & 255) / 255,alpha:1)
        })
    }
}
/// The sign of a tool on a grey disc. The disc turns gold while the tool runs.
struct Glyph: View {
    let item: Tool
    var size: CGFloat = 36
    var on = false
    var body: some View {
        Image(systemName:item.symbol).font(.system(size:size*0.48,weight:.medium)).foregroundStyle(on ? Color.litInk : .ink.opacity(0.9))
            .frame(width:size,height:size).background(on ? Color.disc : .ink.opacity(0.10),in:Circle())
    }
}
struct ActionStyle: ButtonStyle {
    var primary = true
    var height: CGFloat = 34
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.medium)).lineLimit(2).minimumScaleFactor(0.73).multilineTextAlignment(.center).padding(.horizontal,LocaleSettings.compact ? 13 : 9)
            .frame(height:height).foregroundStyle(primary ? Color.canvas : .ink)
            .background(primary ? Color.ink : .hoverFill,in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.75 : 1)
    }
}
struct SmallButton: View {
    var icon: String
    var name: String
    var tint: Color = .muted
    let tap: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action:tap) {
            Image(systemName:icon).font(.system(size:14,weight:.medium)).frame(width:28,height:28)
                .background(hover ? Color.hoverFill : .clear,in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(tint).help(name).accessibilityLabel(name).onHover { hover = $0 }
    }
}
struct Rule: View {
    var body: some View { Rectangle().fill(Color.rule).frame(height:1) }
}
extension Tool {
    var isImportedCopy:Bool {
        guard isScript else { return false }
        let parent=URL(fileURLWithPath:path).deletingLastPathComponent()
        return parent.deletingLastPathComponent().lastPathComponent == "Toolkits" &&
            UUID(uuidString:parent.lastPathComponent) != nil &&
            URL(fileURLWithPath:path).lastPathComponent.hasSuffix(".target.command")
    }
    var folderName: String {
        if isImportedCopy {
            if let name = importedKitName { return L("来自工具包 · %@",name) }
            return L("工具包中的脚本")
        }
        if isWorkflow { return L(category) + "  ·  " + String(action?.steps.count ?? 0) }
        let url = URL(fileURLWithPath:path).deletingLastPathComponent()
        return url.pathComponents.filter { $0 != "/" }.suffix(2).joined(separator:" / ")
    }
}
private let presentationLibraryRoot = Library().folder.standardizedFileURL.path
func compactPath(_ path: String) -> String {
    #if TINYMAND_PREVIEW
    // Keep per-machine temporary directory identifiers out of screenshots.
    if let start = path.range(of:"/Demo/") { return "~/Documents" + path[start.lowerBound...] }
    #endif
    // A display breadcrumb only. Reveal and copy-path always use the original URL.
    let root = presentationLibraryRoot
    if path == root { return L("小令资料库") }
    if path.hasPrefix(root + "/") {
        let relative = String(path.dropFirst(root.count + 1))
        if relative == "Toolkits" || relative.hasPrefix("Toolkits/") {
            let parts = relative.split(separator:"/").dropFirst()
            let suffix = parts.enumerated().map { index, name in
                index == 0 && UUID(uuidString:String(name)) != nil ? String(name.prefix(8)) : String(name)
            }
            return ([L("小令资料库"),L("已导入的工具包")] + suffix).joined(separator:" › ")
        }
        return L("小令资料库") + " › " + relative
    }
    return (path as NSString).abbreviatingWithTildeInPath
}

extension Tool {
    var symbol: String { Look.symbol(self) }
}
let keySymbols = ["power","bolt","sparkles","cpu","globe","terminal","books.vertical","graduationcap","network","wifi",
                  "gamecontroller","pencil.and.outline","chart.line.uptrend.xyaxis","doc.text","waveform","gearshape","paperplane","play","server.rack","folder"]
