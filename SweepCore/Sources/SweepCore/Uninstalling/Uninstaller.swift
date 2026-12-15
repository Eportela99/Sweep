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
// Removes an installed app together with its files.
// The idea: scan once with the app and once as if it were gone. Whatever is a leftover only the second time
// belongs to that app.

import AppKit

// MARK: - Plan

/// An app and everything that only it uses.
public struct UninstallPlan: Sendable {
    public let app: KnownApp
    public let bundle: LeftoverItem
    public let files: [LeftoverItem]
    /// Why Sweep should not uninstall this app itself.
    public let blocker: UninstallBlocker?
    /// Drivers of this app that Sweep leaves in place.
    public let drivers: [String]

    /// Worth ticking from the start: a sure match with nothing personal inside.
    public var suggested: Set<String> {
        Set(files.filter { $0.confidence == .strong && $0.personal.isEmpty && $0.size != nil }.map(\.url.path))
    }
}

// MARK: - Uninstaller

/// Moves an installed app and its files into the holding folder.
public struct Uninstaller: Sendable {
    public let scanner: LeftoverScanner
    public let store: RemovalStore

    public init(scanner: LeftoverScanner = LeftoverScanner(), store: RemovalStore = RemovalStore()) {
        self.scanner = scanner
        self.store = store
    }

    /// An error with a message the person can read.
    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    // MARK: Choosing and planning

    /// Apps a person can remove here. Apple's apps, Sweep itself and Steam games are left out:
    /// macOS protects the first, and Steam removes its own games.
    public static func choices(in inventory: Inventory, home: String = NSHomeDirectory()) -> [KnownApp] {
        inventory.installed.filter { app in
            guard let id = app.identifiers.first else { return false }
            return !id.lowercased().hasPrefix("com.apple.") && id != Inventory.ownIdentifier
                && !app.path.contains("/steamapps/")
                && ["/Applications/", home + "/Applications/"].contains { app.path.hasPrefix($0) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Places that hold services, which stop making sense without their app.
    private static let serviceLocations: Set<String> = ["Startup item", "Background service", "System helper"]

    /// Finds the app's files by asking what would become a leftover without it.
    /// Anything another installed app also has a claim on stays out of the list.
    public func plan(for app: KnownApp, inventory: Inventory) -> UninstallPlan {
        let now = scanner.scan(inventory: inventory)
        let without = scanner.scan(inventory: inventory.removing(app))
        let already = Set(now.groups.flatMap(\.items).map(\.url.path))
        let claims = Dictionary(now.skipped.map { ($0.path, $0.reason) }, uniquingKeysWith: { first, _ in first })
        let ownNames = Set([app.name, app.executable ?? ""].map(Names.normalize).filter { $0.count >= 2 })

        let files = without.groups.flatMap(\.items).filter { !already.contains($0.url.path) && $0.url.path != app.path }
            .map { item -> LeftoverItem in
                let reason = claims[item.url.path] ?? item.reason
                // The scan is unsure about plain names, but here the app is known: "VLC" belongs to VLC.
                // Services nothing else claims would only keep failing, or keep running, without it.
                let isExact = reason == "Used by \(app.name)"
                    || Self.serviceLocations.contains(item.location)
                    || ownNames.contains(Names.normalize(EntryName(item.url.lastPathComponent).core))
                return LeftoverItem(url: item.url, location: item.location, size: item.size, modified: item.modified,
                                    confidence: isExact ? .strong : .check, reason: reason,
                                    needsAdmin: item.needsAdmin, personal: item.personal)
            }
            .sorted { ($0.size ?? 0, $1.url.path) > ($1.size ?? 0, $0.url.path) }

        let facts = LeftoverScanner.measure(app.path)
        // Documents inside an app are its own manuals and samples, not the person's.
        let bundle = LeftoverItem(url: URL(fileURLWithPath: app.path), location: "App", size: facts.size,
                                  modified: facts.modified, confidence: .strong, reason: "The app itself",
                                  needsAdmin: facts.needsAdmin, personal: [])
        return UninstallPlan(app: app, bundle: bundle, files: files, blocker: SystemParts.blocker(for: app, files: files),
                             drivers: SystemParts.drivers(of: app))
    }

    // MARK: Uninstalling

    /// Asks the app to quit, looks at the Mac again, and only moves chosen files that the fresh plan still lists.
    public func uninstall(_ app: KnownApp, files chosen: Set<String>) async throws -> CleanResult {
        // Startup items can reopen the app as soon as it quits, so they stop first.
        let agents = LaunchAgents.stop(Array(chosen))
        defer { LaunchAgents.start(agents) }
        guard await Self.quit(app) else {
            throw Problem("\(app.name) is still open. It may be asking about unsaved work. Quit it and try again. Nothing was changed.")
        }
        return try uninstall(app, files: chosen, inventory: InventoryBuilder.build(), isRunning: !Self.running(app).isEmpty)
    }

    /// The checks and the move. Separate from the function above so tests can run it without real apps.
    func uninstall(_ app: KnownApp, files chosen: Set<String>, inventory: Inventory, isRunning: Bool) throws -> CleanResult {
        guard let current = Self.choices(in: inventory, home: home).first(where: { $0.path == app.path }),
              current.identifiers.first == app.identifiers.first else {
            throw Problem("\(app.name) is no longer where it was. Nothing was changed.")
        }
        if isRunning { throw Problem("\(app.name) is open. Quit it and try again. Nothing was changed.") }
        let plan = plan(for: current, inventory: inventory)
        if let blocker = plan.blocker { throw Problem(blocker.text + " Nothing was changed.") }
        let files = plan.files.filter { chosen.contains($0.url.path) }
        let record = try store.hold(([plan.bundle] + files).map { (app: current.name, item: $0) }, firstIsRequired: true)
        return CleanResult(record: record, noLongerLeftovers: chosen.subtracting(files.map(\.url.path)).sorted(),
                           report: scanner.scan(inventory: record.held.isEmpty ? inventory : inventory.removing(current)))
    }

    /// Tests point this at a temporary folder.
    var home = NSHomeDirectory()

    // MARK: Running apps

    /// The app and any helper that lives inside it.
    public static func running(_ app: KnownApp) -> [NSRunningApplication] {
        let home = URL(fileURLWithPath: app.path).resolvingSymlinksInPath().path
        return NSWorkspace.shared.runningApplications.filter { running in
            guard let path = running.bundleURL?.resolvingSymlinksInPath().path else { return false }
            return path == home || path.hasPrefix(home + "/")
        }
    }

    /// Asks the app to quit, as if the person had chosen Quit. Never forces it,
    /// so an app with unsaved work can still ask about it. Returns whether it closed.
    static func quit(_ app: KnownApp, timeout: TimeInterval = 15) async -> Bool {
        running(app).forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(timeout)
        while !running(app).isEmpty {
            if Date() > deadline { return false }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return true
    }
}
