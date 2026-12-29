import XCTest
import Foundation
import HubCore
@testable import TapRow

final class LanguageTests:XCTestCase {
    private var root:URL {
        URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
    }

    func testSystemAndManualPreference() {
        for (locale,expected) in [("zh-HK","zh-Hant"),("zh-Hans-HK","zh-Hans"),("zh_TW","zh-Hant"),
                                  ("zh-CN","zh-Hans"),("pt-BR","pt-BR"),("pt-PT","pt-PT"),
                                  ("es-MX","es"),("ja-JP","ja"),("ko-KR","ko"),("de-AT","de"),
                                  ("ar-EG","ar"),("he-IL","he"),("no-NO","nb"),("xx-YY","en")] {
            XCTAssertEqual(AppLanguage.resolve("system",preferred:[locale]),expected)
        }
        XCTAssertEqual(AppLanguage.resolve("fr",preferred:["zh-Hans"]), "fr")
        XCTAssertEqual(AppLanguage.resolve("../unknown",preferred:["xx","sv-SE"]), "sv")
        XCTAssertTrue(AppLanguage.rtl("ar")); XCTAssertTrue(AppLanguage.rtl("he"))
        XCTAssertFalse(AppLanguage.rtl("en"))
        XCTAssertEqual(AppLanguage.codes.count,34)
        XCTAssertEqual(AppLanguage.codes.count,AppLanguage.options.count)
    }

    func testEveryLocaleHasCompleteTermsAndSafeSubstitutions() throws {
        func read(_ code:String) throws -> [String:String] {
            try JSONDecoder().decode([String:String].self,from:Data(contentsOf:root.appendingPathComponent("Localization/"+code+".json")))
        }
        let english = try read("en")
        XCTAssertGreaterThan(english.count,950)
        for code in AppLanguage.codes.sorted() {
            let terms = try read(code)
            XCTAssertEqual(Set(terms.keys),Set(english.keys),code)
            for (key,translated) in terms {
                let base = try XCTUnwrap(english[key])
                XCTAssertFalse(translated.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,code+" "+key)
                XCTAssertEqual(translated.components(separatedBy:"%@").count,base.components(separatedBy:"%@").count,code+" "+key)
                XCTAssertEqual(translated.filter{$0=="%"}.count,base.filter{$0=="%"}.count,code+" "+key)
                XCTAssertFalse(translated.contains("TapRow"))
            }
            XCTAssertNotEqual(terms["运行"],terms["停止"],code)
            XCTAssertNotEqual(terms["运行"],terms["先确认"],code)
            XCTAssertNotEqual(terms["取消"],terms["确认并保留按键"],code)
        }
    }

    func testSystemLabelsForBothBundlesAndShortcuts() throws {
        func strings(_ code:String,_ file:String) throws -> [String:String] {
            let url=root.appendingPathComponent("System/"+code+".lproj/"+file+".strings")
            return try XCTUnwrap(try PropertyListSerialization.propertyList(from:Data(contentsOf:url),format:nil) as? [String:String])
        }
        for table in ["InfoPlist","Localizable"] {
            let reference = try strings("en",table)
            for code in AppLanguage.codes.sorted() {
                let values=try strings(code,table)
                XCTAssertEqual(Set(values.keys),Set(reference.keys),code)
                for (key,line) in values {
                    for token in ["%@","${tool}"] {
                        XCTAssertEqual(line.components(separatedBy:token).count,reference[key]?.components(separatedBy:token).count,code+" "+key)
                    }
                }
                if table=="InfoPlist" { XCTAssertEqual(values["CFBundleDisplayName"],code.hasPrefix("zh-") ? "小令":"Tinymand") }
            }
        }
    }

    func testArgumentsAreLiteralAndInvalidFormatsFallBack() {
        XCTAssertEqual(LocaleSettings.interpolate("%@ / %@",args:["100% %@","/a/b"],fallback:"%@ %@"),"100% %@ / /a/b")
        XCTAssertEqual(LocaleSettings.interpolate("%d",args:["%s"],fallback:"File %@"),"File %s")
        XCTAssertEqual(LocaleSettings.interpolate("100% %@",args:["ok"],fallback:""),"100% ok")
    }
}
