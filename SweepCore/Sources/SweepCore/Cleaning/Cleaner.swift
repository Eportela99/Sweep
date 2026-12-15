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
// Cleans the leftovers a person chose. It scans again first, so a file that is back in use is never moved.

import Foundation

// MARK: - Result

/// What a cleaning did.
public struct CleanResult: Sendable {
    /// Nil when nothing chosen was still a leftover.
    public let record: RemovalRecord?
    /// Chosen files that are gone or in use again, so they were not touched.
    public let noLongerLeftovers: [String]
    /// What is left after cleaning.
    public let report: ScanReport
}

// MARK: - Cleaner

/// Moves chosen leftovers into the holding folder.
public struct Cleaner: Sendable {
    public let scanner: LeftoverScanner
    public let store: RemovalStore

    public init(scanner: LeftoverScanner = LeftoverScanner(), store: RemovalStore = RemovalStore()) {
        self.scanner = scanner
        self.store = store
    }

    /// Scans again first and only touches paths that scan still reports. An app installed or opened
    /// since the person looked at the list keeps its files, and no other path can ever be moved.
    public func clean(_ paths: Set<String>, progress: @Sendable (String) -> Void = { _ in }) throws -> CleanResult {
        progress("Checking again before cleaning")
        return try clean(paths, inventory: InventoryBuilder.build())
    }

    /// The same with a known list of apps, so tests can run without looking at this Mac.
    func clean(_ paths: Set<String>, inventory: Inventory) throws -> CleanResult {
        let report = scanner.scan(inventory: inventory)
        // Keep only paths that the new scan still reports. Everything else is ignored, whatever was asked for.
        let chosen = report.groups.flatMap { group in
            group.items.filter { paths.contains($0.url.path) }.map { (app: group.name, item: $0) }
        }
        let missing = paths.subtracting(chosen.map(\.item.url.path)).sorted()
        guard !chosen.isEmpty else { return CleanResult(record: nil, noLongerLeftovers: missing, report: report) }
        let record = try store.hold(chosen)
        return CleanResult(record: record, noLongerLeftovers: missing,
                           report: report.removing(Set(record.held.map(\.originalPath))))
    }
}
