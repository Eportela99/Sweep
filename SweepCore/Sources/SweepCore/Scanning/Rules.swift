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
// Hand-written knowledge that can't be worked out from file names: odd names, shared parts and words that are too
// common to mean anything.
// To teach Sweep about a developer with strange file names, add a VendorRule here and a test in ClassifierTests.

import Foundation

// MARK: - Rule type

/// Files that a developer names in ways no identifier would reveal.
struct VendorRule: Sendable {
    let key: String
    let name: String
    /// Identifier prefixes. An installed app with one of these means the files are in use.
    let identifierPrefixes: [String]
    /// Exact entry names, lowercased, without extension.
    let names: Set<String>
    /// Entry names that start with one of these, lowercased.
    let namePrefixes: [String]

    /// Whether a file name fits this rule.
    func matches(_ entry: EntryName) -> Bool {
        let id = entry.core.lowercased()
        if identifierPrefixes.contains(where: { id == $0 || id.hasPrefix($0 + ".") }) { return true }
        if names.contains(id) { return true }
        return namePrefixes.contains { id.hasPrefix($0) }
    }
}

// MARK: - The lists

/// All the lists in one place, so adding to one needs no change in the code.
enum Rules {
    /// Developers whose files have names that hide who made them.
    static let vendors: [VendorRule] = [
        VendorRule(
            key: "adobe", name: "Adobe", identifierPrefixes: ["com.adobe", "regid.1986-12.com.adobe"],
            names: ["ngl", "csxs", "creativecloud", "photoshopcrashes", "accc_lock", "adcs_lock", "cosy_lock",
                    "cch_growthsdkhelper_lock", "cch_updatenotifier_lock", "cch_upi_lock"],
            namePrefixes: ["adobe"]),
        VendorRule(
            key: "warp", name: "Warp", identifierPrefixes: ["dev.warp"], names: ["warp"], namePrefixes: []),
        VendorRule(
            key: "realvnc", name: "RealVNC", identifierPrefixes: ["com.realvnc"], names: ["realvnc"], namePrefixes: []),
    ]

    /// Friendlier names for apps whose identifier gives little away.
    static let displayNames: [String: String] = [
        "jp.co.capcom.re2us": "Resident Evil 2",
        "com.atebits.tweetie2": "X",
        "com.larian.bg3": "Baldur's Gate 3",
    ]

    /// Code libraries and tools used inside many apps. Their files do not point to one app.
    static let sharedComponents: [String] = [
        "com.amplitude", "com.segment", "com.datadoghq", "com.plausiblelabs", "com.onevcat", "com.breakpad",
        "com.crashlytics", "com.firebase", "com.google.firebase", "com.electron", "com.vercel", "com.bugsnag",
        "com.mixpanel", "io.branch", "io.sentry", "io.fabric", "org.sparkle-project", "org.cups", "org.swift",
        "org.chromium", "org.cocoapods",
    ]

    /// Identifier beginnings shared by unrelated developers, so they say nothing about who made an app.
    static let sharedNamespaces: Set<String> = [
        "com.github", "io.github", "com.gitlab", "com.electron", "com.example", "com.yourcompany",
    ]

    /// Plain names used by macOS, Apple's apps, common libraries and developer tools.
    static let ignoredNames: Set<String> = Set([
        "Logic", "GarageBand", "iLifeMediaBrowser", "ProApps", "Script Editor", "BTServer", "livefsd", "App Store",
        "CrashReporter", "DiskImages", "iCloud", "Music", "Xcode", "Spotlight", "ControlCenter", "Animoji",
        "SESStorage", "icdd", "tipsd", "default.store", "default", "Assistant", "Baseband", "CoreSimulator",
        "DiagnosticReports", "DiagnosticReportsForNewHardware", "DiscRecording", "fsck_hfs", "PhotosSearch",
        "PhotosUpgrade", "PrivacyPreservingMeasurement", "SiriTTSService", "GeoServices", "PassKit", "GameKit",
        "EnergyKit", "JetPackCache", "AMSDataMigratorTool", "ssu", "INSTALLATION", "no_backup", "ByHost",
        "loginwindow", "pbs", "Databases", "LKDC-setup", "MCXTools", "WindowServer", "Xsan", "hidfw-crashlogs",
        "DirectoryService", "OpenDirectory", "SystemConfiguration", "Logging", "Audio", "Apple", "CloudDocs",
        "Knowledge", "FileProvider", "CallHistoryDB", "CallHistoryTransactions", "AddressBook", "Dock", "SyncServices",
        "TokenBucketRateLimiter", "MiniLauncher", "ContextStoreAgent", "GlobalPreferences", "GlobalPreferences_m",
        // Libraries and developer tools.
        "CEF", "Sentry", "SentryCrash", "statsig-cache", "segment", "amplitude", "Mozilla", "pip", "Homebrew",
        "CocoaPods", "node", "node-gyp", "typescript", "bun", "puccinialin", "dotslash", "flutter_engine", "eas-cli",
        "eas-cli-nodejs", "wrangler", "chrome_crashpad_handler", "go-build", "ms-playwright", "Yarn", "pnpm", "deno",
        "electron", "electron-builder", "org.swift.swiftpm",
    ].map(Names.normalize))

    /// Words too common to connect a file to an app.
    static let genericWords: Set<String> = [
        "app", "apps", "client", "desktop", "helper", "agent", "player", "manager", "window", "windows", "remote",
        "microsoft", "studio", "service", "services", "system", "network", "tools", "toolkit", "server", "user",
        "google", "apple", "mobile", "launcher", "browser", "driver", "installer", "utility", "utilities", "software",
        "macos", "main", "test", "beta", "free", "edge", "visual", "plugin", "extension", "handler", "configurator",
    ]
}
