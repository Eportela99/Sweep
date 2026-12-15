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
//
// Stops and starts startup items, so a program doesn't keep running after its files have moved.

import Foundation

// MARK: - Startup items

/// Startup items of the signed-in person. These need no password.
enum LaunchAgents {
    /// Keeps only real startup item files, as a safety check.
    static func filter(_ paths: [String]) -> [String] {
        let folders = ["/Library/LaunchAgents/", NSHomeDirectory() + "/Library/LaunchAgents/"]
        return paths.filter { path in path.hasSuffix(".plist") && folders.contains { path.hasPrefix($0) } }
    }

    /// Returns the ones that were running and have stopped.
    static func stop(_ paths: [String]) -> [String] { filter(paths).filter { launchctl("bootout", $0) } }

    /// Starts items whose file is in place.
    static func start(_ paths: [String]) {
        for path in filter(paths) where FileManager.default.fileExists(atPath: path) { _ = launchctl("bootstrap", path) }
    }

    /// Runs Apple's launchctl tool, which controls startup items. Returns whether it worked.
    private static func launchctl(_ verb: String, _ path: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = [verb, "gui/\(getuid())", path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
