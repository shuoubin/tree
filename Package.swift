// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Shuzhi",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Shuzhi", targets: ["Shuzhi"])
    ],
    targets: [
        .target(
            name: "ShuzhiCore",
            path: "Sources/ShuzhiCore"
        ),
        .executableTarget(
            name: "Shuzhi",
            dependencies: ["ShuzhiCore"],
            path: "Sources/Shuzhi"
        ),
        .testTarget(
            name: "ShuzhiCoreTests",
            dependencies: ["ShuzhiCore"],
            path: "Tests/ShuzhiCoreTests"
        )
    ]
)
