// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PicWing",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PicWingCore", targets: ["PicWingCore"]),
        .executable(name: "PicWing", targets: ["PicWingApp"])
    ],
    targets: [
        .target(
            name: "PicWingCore"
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
