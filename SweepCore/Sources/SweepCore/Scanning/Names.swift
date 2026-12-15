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
// Tools for comparing names. Files are named in many ways, so names are cleaned up before they are compared.

import Foundation

// MARK: - Comparing names

/// Small text helpers. An enum without cases is a common way to group functions in Swift.
enum Names {
    /// First parts that identifiers usually start with, as in com.acme.editor.
    static let topLevel: Set<String> = [
        "com", "org", "net", "io", "dev", "app", "me", "co", "ai", "tv", "eu", "us", "uk", "de", "fr", "es", "it",
        "jp", "cn", "kr", "nl", "se", "no", "fi", "dk", "pl", "ru", "ch", "at", "be", "ca", "au", "br", "in", "is",
        "info", "edu", "gov", "xyz", "cc", "pro", "fm", "gg", "sh", "so", "id", "im", "ws", "one",
    ]

    /// Lowercased letters and digits only, so "Net Pulse", "net-pulse" and "PhotoBox" compare equal.
    static func normalize(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Splits text into lowercase words.
    static func words(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// "com.acme.editor" gives "com.acme"; "jp.co.acme.game" gives "jp.co.acme".
    static func vendorPrefix(_ identifier: String) -> String? {
        let parts = identifier.lowercased().split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return nil }
        if parts.count >= 3, parts[0].count == 2, ["co", "com", "or", "ne"].contains(parts[1]) {
            return parts[0...2].joined(separator: ".")
        }
        return parts[0...1].joined(separator: ".")
    }
}

// MARK: - Taking a file name apart

/// An entry's file name taken apart into the pieces worth matching.
struct EntryName: Sendable {
    let raw: String
    /// The name without extensions, team prefix, "group." prefix, host suffix or leading dot.
    let core: String
    let teamID: String?

    /// Endings that say nothing about the owner.
    private static let suffixes = [
        ".plist", ".binarycookies", ".savedstate", ".xml", ".lockfile", ".localized", ".shipit", ".bak", ".license",
    ]

    // Peels the name layer by layer: leading dots, log numbers, endings, codes, team ID and group prefix.
    init(_ raw: String) {
        self.raw = raw
        var name = raw
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.replacingOccurrences(of: #"\.log(\.old)?(\.\d+)*$"#, with: "", options: .regularExpression)
        var changed = true
        while changed {
            changed = false
            for suffix in Self.suffixes where name.lowercased().hasSuffix(suffix) && name.count > suffix.count {
                name.removeLast(suffix.count)
                changed = true
            }
        }
        // Some apps add an installation code: "acmesupport-0123456789abcdef".
        name = name.replacingOccurrences(of: #"-[0-9a-f]{12,}$"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(
            of: #"\.[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$"#, with: "", options: .regularExpression)

        var team: String?
        if let range = name.range(of: #"^[A-Z0-9]{10}\."#, options: .regularExpression) {
            team = String(name[range].dropLast())
            name.removeSubrange(range)
        }
        for prefix in ["systemgroup.", "group.", "groups."] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        core = name
        teamID = team
    }

    /// True for names that are only a random ID. macOS uses these for some containers.
    var isAnonymous: Bool {
        raw.range(of: #"^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$"#, options: .regularExpression) != nil
    }

    /// Whether the name is shaped like an app identifier, such as com.acme.editor.
    var isIdentifier: Bool {
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        if Names.topLevel.contains(parts[0].lowercased()) { return !core.contains(" ") || parts.count >= 3 }
        return parts.count >= 3 && !core.contains(" ")
    }
}
