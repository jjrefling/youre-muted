// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YoureMuted",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Auto-update. Pinned to the 2.x line; the release notes are at sparkle-project.org.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "YoureMuted",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/YoureMuted",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
