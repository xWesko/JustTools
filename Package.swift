// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Toolbar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Toolbar"),
        .testTarget(name: "ToolbarTests", dependencies: ["Toolbar"]),
    ]
)
