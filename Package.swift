// swift-tools-version: 5.10
import PackageDescription
import Foundation

// Link the decoder statically so a signed app never loads Homebrew at runtime.
// The plain-text reader remains available on builders without Zstandard.
let zstd = ([ProcessInfo.processInfo.environment["TINYMAND_ZSTD_PREFIX"]].compactMap { $0 } +
            [URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent(".build/zstd-macos15").path]).first {
    FileManager.default.fileExists(atPath:$0+"/lib/libzstd.a") && FileManager.default.fileExists(atPath:$0+"/include/zstd.h")
}
let decoders: [Target] = zstd.map { prefix in [
    .target(name:"FrameReader", cSettings:[.unsafeFlags(["-I",prefix+"/include"])],
            linkerSettings:[.unsafeFlags([prefix+"/lib/libzstd.a"])])
]} ?? []

let package = Package(
    name: "Tinymand",
    platforms: [.macOS("15.0")],
    products: [
        .library(name: "HubCore", targets: ["HubCore"]),
        .executable(name: "Tinymand", targets: ["TapRow"]),
        .executable(name: "tinymand-ctl", targets: ["HubCLI"])
    ],
    targets: decoders + [
        .target(name: "HubCore", dependencies: zstd == nil ? [] : ["FrameReader"]),
        .executableTarget(name: "HubCLI", dependencies: ["HubCore"]),
        .executableTarget(name: "TapRow", dependencies: ["HubCore"], path: "Sources/Tinymand"),
        // An extension has no main of its own. The system enters through NSExtensionMain.
        .executableTarget(name: "TinymandWidget", dependencies: ["HubCore"],
                          swiftSettings: [.unsafeFlags(["-application-extension"])],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        .testTarget(name: "HubCoreTests", dependencies: ["HubCore"]),
        .testTarget(name: "TinymandTests", dependencies: ["TapRow", "HubCore"])
    ]
)
