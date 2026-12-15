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
// Checks whether the person has turned on Full Disk Access for Sweep.

import Foundation

/// macOS has no direct way to ask, so Sweep tries to open a file that only apps with access can read.
public enum DiskAccess {
    /// Whether macOS lets this app read protected folders. The probe file exists on every Mac.
    public static var isGranted: Bool {
        guard let handle = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") else { return false }
        try? handle.close()
        return true
    }
}
