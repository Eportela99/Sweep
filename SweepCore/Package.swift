// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SweepCore",
    platforms: [.macOS(.v13)],
    products: [.library(name: "SweepCore", targets: ["SweepCore"])],
    targets: [
        .target(name: "SweepCore"),
        .executableTarget(name: "sweep-scan", dependencies: ["SweepCore"]),
        .executableTarget(name: "sweep-clean", dependencies: ["SweepCore"]),
        .testTarget(name: "SweepCoreTests", dependencies: ["SweepCore"]),
    ]
)
