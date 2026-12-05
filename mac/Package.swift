// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YoureMuted",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "YoureMuted",
            path: "Sources/YoureMuted",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
