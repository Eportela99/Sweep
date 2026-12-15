// swift-tools-version:5.9
//    _____
//   / ___/      _____  ___  ____
//   \__ \ | /| / / _ \/ _ \/ __ \
//  ___/ / |/ |/ /  __/  __/ /_/ /
// /____/|__/|__/\___/\___/ .___/
//                       /_/
// ──────────────────────────────────────
// Developed by Enrique P.F  ·  Sweep
// Finds and removes the files deleted apps leave behind.
// https://github.com/Eportela99/Sweep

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
