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
// The list of folders Sweep looks in. A folder that is not listed here is never scanned, and nothing in it can be
// cleaned.

import Foundation

// MARK: - Scan locations

/// A folder where apps leave files.
public struct ScanLocation: Sendable, Hashable {
    public let label: String
    public let path: String
    /// Whether an entry that has a plain name, not an app identifier, may be reported here.
    public let acceptsPlainNames: Bool

    public init(_ label: String, _ path: String, acceptsPlainNames: Bool = true) {
        self.label = label
        self.path = path
        self.acceptsPlainNames = acceptsPlainNames
    }

    /// The folders where Mac apps usually leave files: first the person's own Library, then the one shared by
    /// everyone on this Mac.
    public static func standard(home: String = NSHomeDirectory()) -> [ScanLocation] {
        let user = home + "/Library/"
        return [
            ScanLocation("App data", user + "Application Support"),
            ScanLocation("Cache", user + "Caches"),
            ScanLocation("Settings", user + "Preferences"),
            ScanLocation("Settings", user + "Preferences/ByHost", acceptsPlainNames: false),
            ScanLocation("Logs", user + "Logs"),
            ScanLocation("Web data", user + "HTTPStorages"),
            ScanLocation("Web data", user + "WebKit"),
            ScanLocation("Window state", user + "Saved Application State"),
            ScanLocation("App container", user + "Containers"),
            ScanLocation("Shared container", user + "Group Containers"),
            ScanLocation("App scripts", user + "Application Scripts"),
            ScanLocation("Startup item", user + "LaunchAgents", acceptsPlainNames: false),
            ScanLocation("Shared app data", "/Library/Application Support"),
            ScanLocation("Shared cache", "/Library/Caches"),
            ScanLocation("Shared settings", "/Library/Preferences", acceptsPlainNames: false),
            ScanLocation("Shared logs", "/Library/Logs"),
            ScanLocation("Startup item", "/Library/LaunchAgents", acceptsPlainNames: false),
            ScanLocation("Background service", "/Library/LaunchDaemons", acceptsPlainNames: false),
            ScanLocation("System helper", "/Library/PrivilegedHelperTools", acceptsPlainNames: false),
            ScanLocation("Shared files", "/Users/Shared", acceptsPlainNames: false),
        ]
    }
}
