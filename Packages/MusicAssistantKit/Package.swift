// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MusicAssistantKit",
    platforms: [
        .tvOS(.v17),
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "MusicAssistantKit", targets: ["MusicAssistantKit"])
    ],
    targets: [
        .target(name: "MusicAssistantKit"),
        .testTarget(
            name: "MusicAssistantKitTests",
            dependencies: ["MusicAssistantKit"]
        ),
    ]
)
