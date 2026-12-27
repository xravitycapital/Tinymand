// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Tinymand",
    platforms: [.macOS("15.0")],
    products: [
        .library(name: "HubCore", targets: ["HubCore"]),
        .executable(name: "Tinymand", targets: ["TapRow"]),
        .executable(name: "tinymand-ctl", targets: ["HubCLI"])
    ],
    targets: [
        .target(name: "HubCore"),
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
