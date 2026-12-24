// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Sentinel",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SentinelCore", targets: ["SentinelCore"]),
        .executable(name: "SentinelApp", targets: ["SentinelApp"]),
        .executable(name: "sentinel-trace", targets: ["SentinelTrace"])
    ],
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.4.0"),
    ],
    targets: [
        .target(
            name: "SentinelCore",
            path: "Sources/SentinelCore"
        ),
        .executableTarget(
            name: "SentinelApp",
            dependencies: [
                "SentinelCore",
                .product(name: "BBCAppShell", package: "BBCGameKit"),
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCFrame", package: "BBCGameKit"),
                .product(name: "BBCIconMask", package: "BBCGameKit"),
            ],
            path: "Sources/SentinelApp",
            resources: [.copy("Resources")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("GameController"),
                .linkedFramework("CoreHaptics")
            ]
        ),
        .executableTarget(
            name: "SentinelTrace",
            dependencies: ["SentinelCore"],
            path: "Sources/SentinelTrace"
        ),
        .testTarget(
            name: "SentinelCoreTests",
            dependencies: ["SentinelCore"],
            path: "Tests/SentinelCoreTests"
        )
    ]
)
