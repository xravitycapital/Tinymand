import Foundation
import SwiftUI
import HubCore

/// Stored identifiers are stable across releases. Labels are always in each language's own script.
enum AppLanguage {
    static let system = "system"
    static let options:[(code:String,name:String)] = [
        ("zh-Hans","简体中文"),
        ("zh-Hant","繁體中文"),
        ("en","English"),
        ("ar","العربية"),
        ("bg","Български"),
        ("ca","Català"),
        ("cs","Čeština"),
        ("da","Dansk"),
        ("de","Deutsch"),
        ("el","Ελληνικά"),
        ("es","Español"),
        ("fi","Suomi"),
        ("fr","Français"),
        ("he","עברית"),
        ("hi","हिन्दी"),
        ("hu","Magyar"),
        ("id","Bahasa Indonesia"),
        ("it","Italiano"),
        ("ja","日本語"),
        ("ko","한국어"),
        ("ms","Bahasa Melayu"),
        ("nb","Norsk bokmål"),
        ("nl","Nederlands"),
        ("pl","Polski"),
        ("pt-BR","Português (Brasil)"),
        ("pt-PT","Português (Portugal)"),
        ("ro","Română"),
        ("ru","Русский"),
        ("sk","Slovenčina"),
        ("sv","Svenska"),
        ("th","ไทย"),
        ("tr","Türkçe"),
        ("uk","Українська"),
        ("vi","Tiếng Việt"),
    ]
    static let codes = Set(options.map(\.code))
    static func resolve(_ selection:String, preferred:[String] = Locale.preferredLanguages) -> String {
        if codes.contains(selection) { return selection }
        for language in preferred {
            let parts = language.lowercased().replacingOccurrences(of:"_",with:"-").split(separator:"-")
            guard let first = parts.first else { continue }
            switch first {
            case "zh","yue":
                if parts.contains("hans") { return "zh-Hans" }
                return first == "yue" || !Set(parts).isDisjoint(with:["tw","hk","mo","hant"]) ? "zh-Hant" : "zh-Hans"
            case "pt": return parts.contains("br") ? "pt-BR" : "pt-PT"
            case "no","nb","nn": return "nb"
            case "iw": return "he"
            case "in": return "id"
            default: if codes.contains(String(first)) { return String(first) }
            }
        }
        return "en"
    }
    static func rtl(_ code:String) -> Bool { ["ar","he"].contains(code) }
}

enum LocaleSettings {
    static var preference:String {
        let value = UserDefaults.standard.string(forKey:"uiLanguage") ?? AppLanguage.system
        return AppLanguage.codes.contains(value) ? value : AppLanguage.system
    }
    private static let lock = NSLock()
    private static var current = AppLanguage.resolve(preference)
    private static var translations = load(current)
    static var code:String { lock.withLock { current } }
    static func label(_ text:String) -> String {
        guard AppLanguage.rtl(code),let c = text.first,c.isASCII && (c.isLetter || c.isNumber) else { return text }
        return "\u{2066}" + text + "\u{2069}"
    }
    static var compact:Bool { ["zh-Hans","zh-Hant","ja","ko"].contains(code) }
    static var terms:[String:String] { lock.withLock { translations } }
    static func apply(_ selection:String) {
        let code = AppLanguage.resolve(selection)
        let next = load(code)
        lock.withLock { current = code; translations = next }
    }
    static func load(_ code:String) -> [String:String] {
        func read(_ name:String) -> [String:String] {
            guard AppLanguage.codes.contains(name),
                  let url = Bundle.main.url(forResource:name,withExtension:"json",subdirectory:"Localization"),
                  let data = try? Data(contentsOf:url),
                  let terms = try? JSONDecoder().decode([String:String].self,from:data) else { return [:] }
            return terms
        }
        let preferred = read(code)
        if code == "zh-Hans" || code == "en" { return preferred }
        return read("en").merging(preferred) { _, value in value }
    }
    /// Insert arguments as literal text. Translation files never become printf format strings.
    static func interpolate(_ value:String, args:[String],fallback:String) -> String {
        guard !args.isEmpty else { return value }
        var parts = value.components(separatedBy:"%@")
        if parts.count != args.count + 1 { parts = fallback.components(separatedBy:"%@") }
        guard parts.count == args.count + 1 else { return fallback }
        return zip(parts.dropFirst(),args).reduce(parts[0]) { $0 + $1.1 + $1.0 }
    }
}

extension Store {
    func selectLanguage(_ value:String) {
        guard value == AppLanguage.system || AppLanguage.codes.contains(value) else { return }
        UserDefaults.standard.set(value,forKey:"uiLanguage")
        LocaleSettings.apply(value)
        notice = ""; status = ""
        language = value
        languageChanged?()
        badge?(!data.arrived.isEmpty)
        if refreshEnabled { surface.publish(self) }
    }
}

struct LanguagePicker:View {
    @EnvironmentObject var store:Store
    var compact = false
    var body:some View {
        let selection = Binding(get:{ store.language },set:{ store.selectLanguage($0) })
        Picker(selection:selection) {
            Text(L("跟随系统")).tag(AppLanguage.system)
            Divider()
            ForEach(AppLanguage.options,id:\.code) { entry in
                Text(verbatim:entry.name).tag(entry.code)
            }
        } label: { Label(L("界面语言"),systemImage:"globe") }
        .pickerStyle(.menu)
        .accessibilityLabel(L("界面语言"))
        .frame(maxWidth:compact ? 200 : .infinity,alignment:.trailing)
    }
}

/// Keep locale and direction synchronized across AppKit windows and their SwiftUI sheets.
struct LanguageRoot<Content:View>: View {
    @ObservedObject var store:Store
    let content:Content
    var body:some View {
        let code = AppLanguage.resolve(store.language)
        content.environmentObject(store)
            .environment(\.locale,Locale(identifier:code))
            .environment(\.layoutDirection,AppLanguage.rtl(code) ? .rightToLeft : .leftToRight)
    }
}

func L(_ key: String,_ args: String...) -> String {
    let table = LocaleSettings.terms
    if table[key] == nil && args.isEmpty {
        for prefix in ["Check title · ","Check caption · ","Check category · ","Check symbol · ","Background required · ","Restore first · ","Conflicting tool · ","Review first · ","Step failed · ","Step changed or busy · ","Include all steps for ","Bind files for ","Already registered: "] where key.hasPrefix(prefix) {
            return (table[prefix] ?? prefix) + key.dropFirst(prefix.count)
        }
    }
    let format = table[key] ?? key
    return LocaleSettings.interpolate(format,args:args,fallback:key)
}
