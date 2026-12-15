import Foundation

public struct CleanResult: Sendable {
    /// Nil when nothing chosen was still a leftover.
    public let record: RemovalRecord?
    /// Chosen files that are gone or in use again, so they were not touched.
    public let noLongerLeftovers: [String]
    /// What is left after cleaning.
    public let report: ScanReport
}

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

    func clean(_ paths: Set<String>, inventory: Inventory) throws -> CleanResult {
        let report = scanner.scan(inventory: inventory)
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
