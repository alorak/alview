// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "alview",
    platforms: [.macOS(.v14)],
    targets: [
        // Swift 6 checks that nothing is shared between threads unsafely.
        .executableTarget(name: "alview"),
        // The tests drive the window from closures that Swift 6 would ask to rewrite.
        .testTarget(name: "alviewTests", dependencies: ["alview"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
