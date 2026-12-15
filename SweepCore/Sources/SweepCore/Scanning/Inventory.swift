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
// Turns the list of apps into lookup tables, so "does any app own this?" can be answered quickly for hundreds of
// files.

import Foundation

// MARK: - Inventory

/// What is on this Mac, prepared for quick lookups.
public struct Inventory: Sendable {
    public let apps: [KnownApp]
    /// Sweep's own identifier, so it never treats itself as a leftover.
    static let ownIdentifier = "com.elportela.Sweep"
    let systemNames: Set<String>
    let toolNames: Set<String>

    /// The app being uninstalled, if this is the Mac without it.
    private var departing: KnownApp?

    let installed: [KnownApp]
    private let installedIDs: [(id: String, app: KnownApp)]
    private let copyIDs: [(id: String, app: KnownApp)]
    private let vendors: [String: KnownApp]
    private let teams: [String: KnownApp]
    private let names: [String: KnownApp]
    private let copyNames: [String: KnownApp]
    private let groups: [String: KnownApp]
    /// Developer names taken from identifiers: "google" from com.google.Chrome.
    private let companies: [String: KnownApp]
    /// Distinctive words from app names and developers, such as "parallels".
    private let words: [(word: String, app: KnownApp)]

    public init(apps: [KnownApp], systemNames: Set<String> = [], toolNames: Set<String> = []) {
        self.apps = apps
        self.systemNames = Set(systemNames.map(Names.normalize))
        self.toolNames = Set(toolNames.map(Names.normalize))
        installed = apps.filter(\.isInstalled)

        // Small helpers used only while building the tables.
        func ids(_ list: [KnownApp]) -> [(id: String, app: KnownApp)] {
            list.flatMap { app in app.identifiers.map { (id: $0.lowercased(), app: app) } }
        }
        func nameTable(_ list: [KnownApp]) -> [String: KnownApp] {
            var table: [String: KnownApp] = [:]
            for app in list {
                var keys = [app.name, app.executable ?? ""]
                if let main = app.identifiers.first?.split(separator: ".").last { keys.append(String(main)) }
                for key in keys.map(Names.normalize) where key.count >= 2 && !Rules.genericWords.contains(key) {
                    table[key] = table[key] ?? app
                }
            }
            return table
        }
        installedIDs = ids(installed)
        copyIDs = ids(apps.filter { !$0.isInstalled })
        names = nameTable(installed)
        copyNames = nameTable(apps.filter { !$0.isInstalled })

        // Each table leads from one kind of clue (developer, team, shared folder, word) to the app behind it.
        var vendors: [String: KnownApp] = [:], teams: [String: KnownApp] = [:]
        var groups: [String: KnownApp] = [:], companies: [String: KnownApp] = [:]
        var words: [String: KnownApp] = [:]
        // Sweep keeps its own files, but being open says nothing about its developer's other apps.
        for app in installed where app.identifiers.first != Inventory.ownIdentifier {
            if let team = app.teamID { teams[team] = teams[team] ?? app }
            for group in app.appGroups { groups[EntryName(group).core.lowercased()] = app }
            for id in app.identifiers {
                guard let vendor = Names.vendorPrefix(id), !Rules.sharedNamespaces.contains(vendor),
                      !Inventory.isShared(id) else { continue }
                vendors[vendor] = vendors[vendor] ?? app
            }
            var candidates = Names.words(app.name)
            if let id = app.identifiers.first, let vendor = Names.vendorPrefix(id),
               !Rules.sharedNamespaces.contains(vendor), let company = vendor.split(separator: ".").last {
                candidates.append(contentsOf: Names.words(String(company)))
                if company != "apple" { companies[Names.normalize(String(company))] = app }
            }
            for word in candidates where word.count >= 4 && !Rules.genericWords.contains(word) {
                words[word] = words[word] ?? app
            }
        }
        // Helpers kept outside Applications can reveal a developer's other names.
        for copy in apps where !copy.isInstalled {
            guard let team = copy.teamID, let owner = teams[team], let id = copy.identifiers.first,
                  let vendor = Names.vendorPrefix(id), !Rules.sharedNamespaces.contains(vendor),
                  !Inventory.isShared(id), let company = vendor.split(separator: ".").last else { continue }
            vendors[vendor] = vendors[vendor] ?? owner
            companies[Names.normalize(String(company))] = companies[Names.normalize(String(company))] ?? owner
        }
        self.vendors = vendors
        self.teams = teams
        self.groups = groups
        self.companies = companies
        self.words = words.map { (word: $0.key, app: $0.value) }.sorted { $0.word.count > $1.word.count }
    }

    /// This Mac as it would be without one app.
    func removing(_ app: KnownApp) -> Inventory {
        var rest = Inventory(apps: apps.filter { $0.path != app.path && !$0.path.hasPrefix(app.path + "/") },
                             systemNames: systemNames, toolNames: toolNames)
        rest.departing = app
        return rest
    }

    /// Whether a file carries the exact ID of the app being uninstalled, or of one of its helpers.
    func isDeparting(identifier: String) -> Bool {
        let id = identifier.lowercased()
        return departing?.identifiers.contains { id == $0.lowercased() || id.hasPrefix($0.lowercased() + ".") } ?? false
    }

    /// Whether an identifier belongs to a library that many apps use.
    static func isShared(_ identifier: String) -> Bool {
        let id = identifier.lowercased()
        return Rules.sharedComponents.contains { id == $0 || id.hasPrefix($0 + ".") }
    }

    /// Whether two identifiers belong together, such as com.acme.editor and com.acme.editor.helper.
    private static func related(_ a: String, _ b: String) -> Bool {
        a == b || a.hasPrefix(b + ".") || (b.hasPrefix(a + ".") && a.split(separator: ".").count >= 3)
    }

    // MARK: Lookups

    /// The installed app with this identifier.
    func installedApp(identifier: String) -> KnownApp? {
        let id = identifier.lowercased()
        return installedIDs.first { Self.related(id, $0.id) }?.app
    }

    /// An app with this identifier outside the Applications folders.
    func copy(identifier: String) -> KnownApp? {
        let id = identifier.lowercased()
        return copyIDs.first { Self.related(id, $0.id) }?.app
    }

    // The same question asked by name, by developer team and by shared folder.
    func copy(name: String) -> KnownApp? { copyNames[Names.normalize(name)] }
    func app(team: String) -> KnownApp? { teams[team] }
    func app(declaringGroup name: String) -> KnownApp? { groups[name.lowercased()] }

    /// An installed app from the same developer.
    func app(sharingDeveloperOf id: String) -> KnownApp? {
        guard let vendor = Names.vendorPrefix(id) else { return nil }
        if let app = vendors[vendor] { return app }
        guard !Rules.sharedNamespaces.contains(vendor) else { return nil }
        // "com.cisco.webex.meetings" belongs with an installed app called Webex.
        let parts = Set(id.split(separator: ".").dropFirst().map { Names.normalize(String($0)) }.filter { $0.count >= 5 })
        return words.first { parts.contains($0.word) }?.app
    }

    /// The installed app whose developer also signed something kept inside this folder.
    func app(signingContentsOf folder: String) -> KnownApp? {
        for app in apps where !app.isInstalled && app.path.hasPrefix(folder + "/") {
            if let team = app.teamID, let match = teams[team] { return match }
        }
        return nil
    }

    /// An installed app whose name looks related. The loosest check, so it runs last.
    func app(named text: String) -> KnownApp? {
        let name = Names.normalize(text)
        if let exact = names[name] ?? companies[name] { return exact }
        if let first = Names.words(text).first, first.count >= 4, !Rules.genericWords.contains(first) {
            if let match = words.first(where: { $0.word == first || (first.count >= 5 && $0.word.hasPrefix(first)) }) {
                return match.app
            }
        }
        if let match = words.first(where: { $0.word == name }) { return match.app }
        if let match = words.first(where: { $0.word.count >= 5 && name.hasPrefix($0.word) }) { return match.app }
        let parts = Names.words(text).filter { $0.count >= 5 && !Rules.genericWords.contains($0) }
        return words.first { parts.contains($0.word) }?.app
    }

    /// An installed app covered by a hand-written rule.
    func hasApp(matching rule: VendorRule) -> KnownApp? {
        installedIDs.first { entry in
            rule.identifierPrefixes.contains { entry.id == $0 || entry.id.hasPrefix($0 + ".") }
        }?.app
    }
}
