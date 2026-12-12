// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PicWing",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PicWingCore", targets: ["PicWingCore"]),
        .executable(name: "PicWing", targets: ["PicWingApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", exact: "0.7.1")
    ],
    targets: [
        .target(
            name: "PicWingCore",
            dependencies: [.product(name: "Markdown", package: "swift-markdown")],
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "PicWingApp",
            dependencies: ["PicWingCore"]
        ),
        .testTarget(
            name: "PicWingCoreTests",
            dependencies: ["PicWingCore"]
        ),
        .testTarget(
            name: "PicWingAppTests",
            dependencies: ["PicWingApp", "PicWingCore"]
        )
    ]
)
