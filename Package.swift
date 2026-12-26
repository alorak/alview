// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "alview",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "alview"),
        .testTarget(name: "alviewTests", dependencies: ["alview"]),
    ]
)
