// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SoundStay",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SoundStay",
            path: "Sources/SoundStay",
            // Main-thread-only menu bar tool; strict concurrency is all noise against old C/ObjC APIs.
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
