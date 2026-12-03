// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DeviceBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "DeviceBar",
            path: "Sources/DeviceBar",
            // Main-thread-only menu bar tool; strict concurrency is all noise against old C/ObjC APIs.
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
