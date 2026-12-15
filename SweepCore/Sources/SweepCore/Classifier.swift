import Foundation

/// What is on this Mac, prepared for quick lookups.
public struct Inventory: Sendable {
    public let apps: [KnownApp]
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

    static func isShared(_ identifier: String) -> Bool {
        let id = identifier.lowercased()
        return Rules.sharedComponents.contains { id == $0 || id.hasPrefix($0 + ".") }
    }

    private static func related(_ a: String, _ b: String) -> Bool {
        a == b || a.hasPrefix(b + ".") || (b.hasPrefix(a + ".") && a.split(separator: ".").count >= 3)
    }

    func installedApp(identifier: String) -> KnownApp? {
        let id = identifier.lowercased()
        return installedIDs.first { Self.related(id, $0.id) }?.app
    }

    func copy(identifier: String) -> KnownApp? {
        let id = identifier.lowercased()
        return copyIDs.first { Self.related(id, $0.id) }?.app
    }

    func copy(name: String) -> KnownApp? { copyNames[Names.normalize(name)] }
    func app(team: String) -> KnownApp? { teams[team] }
    func app(declaringGroup name: String) -> KnownApp? { groups[name.lowercased()] }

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

    func hasApp(matching rule: VendorRule) -> KnownApp? {
        installedIDs.first { entry in
            rule.identifierPrefixes.contains { entry.id == $0 || entry.id.hasPrefix($0 + ".") }
        }?.app
    }
}

enum Verdict: Equatable {
    case skip(String)
    case leftover(key: String, name: String, confidence: Confidence, reason: String)
    case unidentified
}

/// Decides who a file belongs to from its name alone. Touches no files, so it is easy to test.
struct Classifier {
    let inventory: Inventory

    func classify(_ raw: String, acceptsPlainNames: Bool = true) -> Verdict {
        let entry = EntryName(raw)
        let core = entry.core
        if entry.isAnonymous { return .unidentified }
        if core.isEmpty || core == "DS_Store" || core == "localized" { return .skip("Part of macOS") }

        let lower = core.lowercased()
        if lower.hasPrefix("com.apple") || lower.contains(".com.apple.") || lower.hasPrefix("is.workflow") {
            return .skip("Part of macOS")
        }

        if let rule = Rules.vendors.first(where: { $0.matches(entry) }) {
            if let app = inventory.hasApp(matching: rule) { return .skip("Used by \(app.name)") }
            return .leftover(key: rule.key, name: rule.name, confidence: .strong,
                             reason: "Known \(rule.name) file, and no \(rule.name) app is installed")
        }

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
