// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacIsland",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MacIslandCore"),
        .executableTarget(name: "MacIsland", dependencies: ["MacIslandCore"]),
        .testTarget(name: "MacIslandCoreTests", dependencies: ["MacIslandCore"])
    ]
)
