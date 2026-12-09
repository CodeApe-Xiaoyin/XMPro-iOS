// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XMProCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "XMProCore", targets: ["XMProCore"]),
    ],
    targets: [
        .target(
            name: "XMProCore",
            path: "Sources/Core"
        ),
        .testTarget(
            name: "XMProCoreTests",
            dependencies: ["XMProCore"],
            path: "Tests/XMProCoreTests"
        ),
    ]
)
