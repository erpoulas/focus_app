// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BlockerCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "BlockerCore", targets: ["BlockerCore"])],
    targets: [
        .target(name: "BlockerCore"),
        .testTarget(name: "BlockerCoreTests", dependencies: ["BlockerCore"]),
    ]
)
