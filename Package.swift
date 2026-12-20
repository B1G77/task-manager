// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaskManager",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "TaskManager",
            path: "Sources/TaskManager",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
