import Foundation

enum LocaleSettings {
    static let code: String = {
        if let key = UserDefaults.standard.string(forKey:"uiLanguage"),["zh-Hans","en"].contains(key) { return key }
        return "zh-Hans"
    }()
    static let terms: [String:String] = {
        guard let url = Bundle.main.url(forResource:code,withExtension:"json",subdirectory:"Localization"),
              let data = try? Data(contentsOf:url),
              let terms = try? JSONDecoder().decode([String:String].self,from:data) else { return [:] }
        return terms
    }()
}
func L(_ key: String,_ args: String...) -> String {
    let table = LocaleSettings.terms
    if table[key] == nil && args.isEmpty {
        for prefix in ["Check title · ","Check caption · ","Check category · ","Check symbol · ","Background required · ","Restore first · ","Conflicting tool · ","Review first · ","Step failed · ","Step changed or busy · ","Include all steps for ","Bind files for ","Already registered: "] where key.hasPrefix(prefix) {
            return (table[prefix] ?? prefix) + key.dropFirst(prefix.count)
        }
    }
    let format = table[key] ?? key
    guard !args.isEmpty else { return format }
    return String(format:format,arguments:args)
}
