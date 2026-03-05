// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "default-input-device",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "default-input-device",
            path: "Sources",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
