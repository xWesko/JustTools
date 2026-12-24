// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "JustTools",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "JustTools"),
        .testTarget(name: "JustToolsTests", dependencies: ["JustTools"]),
    ]
)
