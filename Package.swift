// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Printou",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Printou",
            path: "Sources/Printou",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
