// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaskManager",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "TaskManager",
            dependencies: ["HotKey"],
            path: "Sources/TaskManager",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Background helper that keeps ⌘⇧Esc working after Task Manager quits.
        .executableTarget(
            name: "TaskManagerLauncher",
            dependencies: ["HotKey"],
            path: "Sources/Launcher",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "HotKey",
            path: "Sources/HotKey",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
