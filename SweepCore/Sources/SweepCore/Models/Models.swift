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
// The basic types the rest of SweepCore passes around: an app, a leftover file, a group of them and a scan result.
// They only hold information and do no work.

import Foundation

// MARK: - How sure Sweep is

/// How sure the scanner is that a file belongs to an app that is gone.
public enum Confidence: String, Sendable, Codable {
    /// An exact app identifier or a hand-checked rule matched.
    case strong
    /// Only a name matched, or a copy of the app still exists somewhere. A person should look.
    case check
}

// MARK: - Apps

/// An app found on this Mac.
public struct KnownApp: Sendable, Hashable {
    public var name: String
    public var path: String
    /// The app's own bundle identifier followed by those of its helpers and extensions.
    public var identifiers: [String]
    public var executable: String?
    public var teamID: String?
    /// Shared folders the app declares in its signature.
    public var appGroups: [String]
    /// False for copies outside the Applications folders (build products, downloads, helpers).
    public var isInstalled: Bool

    public init(name: String, path: String, identifiers: [String], executable: String? = nil,
                teamID: String? = nil, appGroups: [String] = [], isInstalled: Bool = true) {
        self.name = name
        self.path = path
        self.identifiers = identifiers
        self.executable = executable
        self.teamID = teamID
        self.appGroups = appGroups
        self.isInstalled = isInstalled
    }
}

// MARK: - Leftovers

/// One file or folder left behind.
public struct LeftoverItem: Identifiable, Sendable, Hashable {
    public var id: String { url.path }
    public let url: URL
    public let location: String
    /// Nil when macOS would not let the scanner look inside.
    public let size: Int64?
    public let modified: Date?
    public let confidence: Confidence
    public let reason: String
    /// Owned by the system, so removing it would need an administrator password.
    public let needsAdmin: Bool
    /// Saves or documents found inside. Says nothing when `size` is nil, because macOS hid the contents.
    public let personal: Set<PersonalFiles>
}

/// Everything left behind by one app.
public struct LeftoverGroup: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let items: [LeftoverItem]

    /// The same group with only some of its items, or nil when none remain.
    public func filtered(_ isIncluded: (LeftoverItem) -> Bool) -> LeftoverGroup? {
        let kept = items.filter(isIncluded)
        return kept.isEmpty ? nil : LeftoverGroup(id: id, name: name, items: kept)
    }

    /// Total size of the items that could be measured.
    public var size: Int64 { items.reduce(0) { $0 + ($1.size ?? 0) } }
    /// Whether at least one item could not be measured.
    public var hasUnknownSize: Bool { items.contains { $0.size == nil } }
    /// Every kind of personal file found in the group.
    public var personal: Set<PersonalFiles> { items.reduce(into: []) { $0.formUnion($1.personal) } }
    /// A group is only as certain as its least certain item.
    public var confidence: Confidence { items.allSatisfy { $0.confidence == .strong } ? .strong : .check }
}

// MARK: - Scan result

/// A file that Sweep left alone, and why.
public struct SkippedEntry: Sendable, Hashable {
    public let path: String
    public let reason: String
}

/// Everything one scan found.
public struct ScanReport: Sendable {
    public let groups: [LeftoverGroup]
    public let skipped: [SkippedEntry]
    /// Folders macOS would not let the scanner open.
    public let unreadable: [String]
    /// Entries with anonymous names whose owner could not be read.
    public let unidentified: [String]
    public let installedAppCount: Int

    /// Kept files worth showing to a person: everything except the parts of macOS,
    /// plus folders whose owner is hidden.
    public var reviewableSkips: [SkippedEntry] {
        skipped.filter { !$0.reason.hasPrefix("Part of macOS") }
            + unidentified.map { SkippedEntry(path: $0, reason: "macOS hides the owner") }
    }

    /// The same report without files that were just moved away.
    func removing(_ paths: Set<String>) -> ScanReport {
        let remaining = groups.compactMap { $0.filtered { !paths.contains($0.url.path) } }
        return ScanReport(groups: remaining, skipped: skipped, unreadable: unreadable,
                          unidentified: unidentified, installedAppCount: installedAppCount)
    }

    // Totals for the top of the results page.
    public var totalSize: Int64 { groups.reduce(0) { $0 + $1.size } }
    public var itemCount: Int { groups.reduce(0) { $0 + $1.items.count } }
}
