// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Clipy",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        // All application logic (models, capture, store, hotkey, paste, UI).
        .target(
            name: "ClipyKit",
            path: "Sources/ClipyKit"
        ),
        // Thin executable shell.
        .executableTarget(
            name: "Clipy",
            dependencies: ["ClipyKit"],
            path: "Sources/Clipy"
        ),
        // Minimal XCTest-compatible harness (Apple's XCTest ships only with full Xcode).
        .target(
            name: "XCTest",
            path: "Sources/XCTestShim"
        ),
        .executableTarget(
            name: "ClipyTests",
            dependencies: ["ClipyKit", "XCTest"],
            path: "Tests/ClipyTests"
        )
    ]
)
