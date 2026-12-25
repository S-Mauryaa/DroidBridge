// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DroidBridge",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DroidBridgeCore", targets: ["DroidBridgeCore"]),
        .executable(name: "DroidBridge", targets: ["DroidBridge"])
    ],
    targets: [
        .target(
            name: "DroidBridgeCore",
            path: "Sources/DroidBridgeCore"
        ),
        .executableTarget(
            name: "DroidBridge",
            dependencies: ["DroidBridgeCore"],
            path: "Sources/DroidBridge"
        ),
        .testTarget(
            name: "DroidBridgeCoreTests",
            dependencies: ["DroidBridgeCore"],
            path: "Tests/DroidBridgeCoreTests"
        )
    ]
)
