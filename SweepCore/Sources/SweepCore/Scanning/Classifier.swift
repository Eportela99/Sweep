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
// The brain of Sweep. It takes one file name and decides: keep it, report it as a leftover, or admit that the
// owner is unknown.
// The checks run from the surest to the loosest, and the first one that applies wins. The order matters.

import Foundation

// MARK: - Answer

/// The three possible answers.
enum Verdict: Equatable {
    case skip(String)
    case leftover(key: String, name: String, confidence: Confidence, reason: String)
    case unidentified
}

// MARK: - Classifier

/// Decides who a file belongs to from its name alone. Touches no files, so it is easy to test.
struct Classifier {
    let inventory: Inventory

    /// Runs every check in order for one file name.
    func classify(_ raw: String, acceptsPlainNames: Bool = true) -> Verdict {
        let entry = EntryName(raw)
        let core = entry.core
        if entry.isAnonymous { return .unidentified }
        if core.isEmpty || core == "DS_Store" || core == "localized" { return .skip("Part of macOS") }

        // 1. Anything from Apple stays.
        let lower = core.lowercased()
        if lower.hasPrefix("com.apple") || lower.contains(".com.apple.") || lower.hasPrefix("is.workflow") {
            return .skip("Part of macOS")
        }

        // 2. Hand-written rules for developers with odd file names.
        if let rule = Rules.vendors.first(where: { $0.matches(entry) }) {
            if let app = inventory.hasApp(matching: rule) { return .skip("Used by \(app.name)") }
            return .leftover(key: rule.key, name: rule.name, confidence: .strong,
                             reason: "Known \(rule.name) file, and no \(rule.name) app is installed")
        }

        // 3. An installed app, its developer or its shared folder claims the file.
        if let app = inventory.installedApp(identifier: core) { return .skip("Used by \(app.name)") }
        // Its own ID says more than its developer, who may have other apps here.
        if entry.isIdentifier, inventory.isDeparting(identifier: core), !Inventory.isShared(core),
           inventory.app(declaringGroup: core) == nil {
            let (key, name) = Self.owner(ofIdentifier: core)
            return .leftover(key: key, name: name, confidence: .strong, reason: "Uses the ID \(core)")
        }
        if let team = entry.teamID, let app = inventory.app(team: team) { return .skip("Same developer as \(app.name)") }
        if let app = inventory.app(declaringGroup: core) { return .skip("Shared folder of \(app.name)") }
        if Inventory.isShared(core) { return .skip("Shared component") }

        // 4. The name is an identifier such as com.acme.editor, and no installed app uses it.
        if entry.isIdentifier {
            if let app = inventory.app(sharingDeveloperOf: core) { return .skip("Same developer as \(app.name)") }
            let (key, name) = Self.owner(ofIdentifier: core)
            if let copy = inventory.copy(identifier: core) {
                if let team = copy.teamID, let app = inventory.app(team: team) {
                    return .skip("Same developer as \(app.name)")
                }
                return .leftover(key: key, name: name, confidence: .check,
                                 reason: "Not in Applications, but a copy exists at \(copy.path)")
            }
            return .leftover(key: key, name: name, confidence: .strong, reason: "No installed app uses the ID \(core)")
        }

        // 5. The name is ordinary text. That is weaker evidence, so these always need a check.
        let plain = Names.normalize(core)
        if core.hasPrefix("default.store") || Rules.ignoredNames.contains(plain) || inventory.systemNames.contains(plain) { return .skip("Part of macOS or a shared tool") }
        if let app = inventory.app(named: core) { return .skip("Looks related to \(app.name)") }
        if inventory.toolNames.contains(plain) { return .skip("Belongs to a command-line tool") }
        guard acceptsPlainNames else { return .skip("Owner unclear") }
        if let copy = inventory.copy(name: core) {
            return .leftover(key: plain, name: core, confidence: .check,
                             reason: "Not in Applications, but a copy exists at \(copy.path)")
        }
        return .leftover(key: plain, name: core, confidence: .check, reason: "No installed app has this name")
    }

    /// Picks the most telling part of an identifier: "com.acme.editor.helper" belongs to "editor".
    static func owner(ofIdentifier id: String) -> (key: String, name: String) {
        let lower = id.lowercased()
        if let known = Rules.displayNames.first(where: { lower == $0.key || lower.hasPrefix($0.key + ".") }) {
            return (Names.normalize(known.value), known.value)
        }
        let parts = id.split(separator: ".").map(String.init)
        let vendorLength = Names.vendorPrefix(id)?.split(separator: ".").count ?? 1
        let rest = parts.dropFirst(vendorLength)
        let name = rest.first { !Rules.genericWords.contains($0.lowercased()) } ?? parts[min(vendorLength, parts.count) - 1]
        return (Names.normalize(name), name)
    }
}
