import Foundation
import XCTest
@testable import HubCore

final class BrandingTests:XCTestCase {
    private var root:URL { URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private func plist(_ path:String) throws -> [String:Any] {
        let bytes = try Data(contentsOf:root.appendingPathComponent(path))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from:bytes,format:nil) as? [String:Any])
    }

    func testLocalizedNamesAndStableDocumentIdentity() throws {
        let app = try plist("Resources/Info.plist")
        let widget = try plist("Resources/Widget/Info.plist")
        XCTAssertEqual(app["CFBundleIdentifier"] as? String,"xyz.xravity.taprow")
        XCTAssertEqual(widget["CFBundleIdentifier"] as? String,"xyz.xravity.taprow.widget")
        XCTAssertEqual(app["CFBundleDisplayName"] as? String,"Tinymand")
        XCTAssertEqual(widget["CFBundleDisplayName"] as? String,"Tinymand")
        let types = try XCTUnwrap(app["UTExportedTypeDeclarations"] as? [[String:Any]])
        XCTAssertEqual(types.first?["UTTypeIdentifier"] as? String,"xyz.xravity.taprow.kit")
        let tags = try XCTUnwrap(types.first?["UTTypeTagSpecification"] as? [String:Any])
        XCTAssertEqual(tags["public.filename-extension"] as? [String],["tinymandkit","taprowkit"])
        let schemes = try XCTUnwrap(app["CFBundleURLTypes"] as? [[String:Any]])
        XCTAssertEqual(schemes.first?["CFBundleURLSchemes"] as? [String],["tinymand","taprow"])
        for (language,name) in [("en","Tinymand"),("zh-Hans","小令")] {
            let folder = "Resources/System/" + language + ".lproj/"
            let info = try plist(folder + "InfoPlist.strings")
            let strings = try plist(folder + "Localizable.strings")
            let appStrings = try JSONDecoder().decode([String:String].self,from:Data(contentsOf:root.appendingPathComponent("Resources/Localization/"+language+".json")))
            XCTAssertEqual(info["CFBundleDisplayName"] as? String,name)
            XCTAssertEqual(info["CFBundleName"] as? String,name)
            XCTAssertEqual(strings["小令"] as? String,name)
            XCTAssertEqual(appStrings["小令"],name)
            XCTAssertFalse((Array(appStrings.values) + strings.values.compactMap { $0 as? String } + info.values.compactMap { $0 as? String }).contains{ $0.contains("TapRow") })
        }
    }

    func testOldLibraryAndExistingKitAfterDisplayNameChange() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let library = Library(folder:folder.appendingPathComponent("Application Support/TapRow"))
        XCTAssertTrue(Library().folder.path.hasSuffix("/Library/Application Support/TapRow"))
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var previous = Catalog()
        previous.keepLogs = false
        for i in 0..<3 {
            let url = folder.appendingPathComponent("tool-\(i).command")
            try Data("#!/bin/sh\necho test\n".utf8).write(to:url)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
            var tool = Tool(path:url.path,category:"Test")
            if i != 2 { tool.approved[tool.path] = try Script.read(tool.path).digest }
            previous.items.append(tool)
        }
        previous.pin([previous.items[1].id,previous.items[0].id])
        try library.save(previous)
        var after = try library.load()
        XCTAssertEqual(after.version,2)
        XCTAssertEqual(previous.items,after.items)
        XCTAssertFalse(after.keepLogs)
        XCTAssertEqual(after.pinned.map(\.id),previous.pinned.map(\.id))
        XCTAssertTrue(after.items[2].approved.isEmpty)
        for item in after.pinned {
            try item.validateTrust()
            XCTAssertEqual(Address(URL(string:"taprow://tool/" + item.id.uuidString)!),.tool(item.id))
        }
        try after.updateSpace(id:nil,name:"Test",members:[after.items[0].id])
        try library.save(after)
        let current = try library.load()
        XCTAssertEqual(current.defaultKeys,previous.pinned)
        XCTAssertEqual(current.items,previous.items)
        XCTAssertEqual(try ToolKit.read(root.appendingPathComponent("Examples/Writing-zh-Hans.tinymandkit")).format,"taprow.kit")
        XCTAssertEqual(try Layout.read(root.appendingPathComponent("Examples/writing.layout.json")).format,"taprow.layout")
    }
}
