// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "LoLClip",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "lolclip",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "lolclipTests",
            dependencies: ["lolclip"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
