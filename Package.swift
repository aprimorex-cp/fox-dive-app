// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FoxDive",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MaosCore"),
        .executableTarget(name: "FoxDive", dependencies: ["MaosCore"]),
        .testTarget(name: "MaosCoreTests", dependencies: ["MaosCore"]),
    ],
    swiftLanguageModes: [.v5]
)
