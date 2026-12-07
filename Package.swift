// swift-tools-version:6.0
// Mitty, a desktop cat for macOS. Build the app with ./build.sh; run the tests with `swift test`.
import PackageDescription

let package = Package(
    name: "Mitty",
    platforms: [.macOS(.v14)],          // Swift Testing needs 14+ with the Command Line Tools
    products: [
        .executable(name: "Mitty", targets: ["Mitty"]),
    ],
    targets: [
        // Testable model: animation, world geometry, physics, behaviour. No AppKit.
        .target(name: "MittyCore"),
        // The AppKit shell: panel, rendering, menu bar. Swift 5 mode until its concurrency is
        // checked (Swift 6 mode turns that into errors).
        .executableTarget(
            name: "Mitty",
            dependencies: ["MittyCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "MittyCoreTests", dependencies: ["MittyCore"]),
    ]
)
