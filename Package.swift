// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClaudeMonitor",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "ClaudeMonitor", targets: ["ClaudeMonitor"])],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1")
    ],
    targets: [
        // Data, providers and persistence. No UI imports.
        .target(name: "MonitorCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        // Views and presentation state.
        .target(name: "MonitorUI", dependencies: ["MonitorCore"]),
        // The menu bar app.
        .executableTarget(name: "ClaudeMonitor", dependencies: ["MonitorCore", "MonitorUI"]),
        // Development tool: renders views with fixtures to PNG. Never bundled.
        .executableTarget(name: "UIPreview", dependencies: ["MonitorCore", "MonitorUI"]),
        .testTarget(name: "MonitorCoreTests", dependencies: ["MonitorCore"]),
    ],
    swiftLanguageModes: [.v6]
)
