import Foundation

/// One file or folder Sweep tried to move out of the Library.
public struct RemovedEntry: Identifiable, Sendable, Hashable, Codable {
    public enum Status: String, Sendable, Codable {
        /// In Sweep's holding folder, can be put back.
        case held
        case restored
        case deleted
        /// Never moved. `note` says why.
        case failed
    }

    public let id: Int
    public let app: String
    public let originalPath: String
    public let size: Int64?
    public internal(set) var status: Status
    public internal(set) var note: String?
    /// Saves or documents inside. Nil when not known.
    public internal(set) var personal: Set<PersonalFiles>?

    var name: String { (originalPath as NSString).lastPathComponent }
    public var isApp: Bool { name.hasSuffix(".app") }
    /// A held app gets another ending, so macOS doesn't offer to open it.
    var heldName: String { isApp ? name + ".held" : name }
}

/// Everything moved by one cleaning.
public struct RemovalRecord: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let date: Date
    public internal(set) var entries: [RemovedEntry]

    public var held: [RemovedEntry] { entries.filter { $0.status == .held } }
    public var failed: [RemovedEntry] { entries.filter { $0.status == .failed } }
    public var heldSize: Int64 { held.reduce(0) { $0 + ($1.size ?? 0) } }
    public var heldPersonal: Set<PersonalFiles> { held.reduce(into: []) { $0.formUnion($1.personal ?? []) } }
    public var appNames: [String] { Array(Set(entries.map(\.app))).sorted() }

    /// The part of this cleaning that came from one app.
    public func only(app: String) -> RemovalRecord {
        RemovalRecord(id: id, date: date, entries: entries.filter { $0.app == app })
    }
}

/// Holds cleaned files until they are put back or deleted for good, and remembers both.
///
/// Layout: `<root>/<record id>/record.json` and `<root>/<record id>/files/<entry id>/<original name>`,
/// with `.held` added to the name of an app.
public struct RemovalStore: Sendable {
    public let root: URL

    public init(root: URL = RemovalStore.standardRoot) { self.root = root }

    /// Sweep's own folder. The scanner never reports it.
    public static var ownFolder: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Sweep")
    }
    public static var standardRoot: URL { ownFolder.appendingPathComponent("Removed") }

    /// Newest first. A record that can't be read is left on disk and not listed.
    public func records() -> [RemovalRecord] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap { UUID(uuidString: $0) }.compactMap(load).sorted { $0.date > $1.date }
    }

    /// Moves items into the holding folder. The plan is saved before the first file moves,
    /// so an interrupted cleaning can still be undone.
    /// With `firstIsRequired`, the rest stays put when the first item can't be moved.
    func hold(_ items: [(app: String, item: LeftoverItem)], firstIsRequired: Bool = false) throws -> RemovalRecord {
        var record = RemovalRecord(id: UUID(), date: Date(), entries: items.enumerated().map { index, pair in
            RemovedEntry(id: index, app: pair.app, originalPath: pair.item.url.path, size: pair.item.size, status: .held,
                         personal: pair.item.size == nil ? nil : pair.item.personal)
        })
        try save(record)
        for index in record.entries.indices {
            let entry = record.entries[index]
            do {
                if firstIsRequired, index > 0, record.entries[0].status == .failed {
                    throw Problem("Not moved, because \(record.entries[0].name) could not be moved")
                }
                if items[index].item.needsAdmin { throw Problem("Needs an administrator password, which Sweep can’t use yet") }
                let target = heldURL(entry, in: record)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(atPath: entry.originalPath, toPath: target.path)
            } catch {
                record.entries[index].status = .failed
                record.entries[index].note = Self.explain(error)
            }
        }
        try save(record)
        return record
    }

    /// Puts files back where they were. Never overwrites: a file whose place is taken stays held.
    /// Give an app's name to leave the rest of the cleaning as it is.
    public func restore(_ id: UUID, app: String? = nil) throws -> RemovalRecord {
        try update(id, app: app) { entry, held in
            let original = URL(fileURLWithPath: entry.originalPath)
            if Self.exists(original.path) { throw Problem("Something new is already in its place") }
            try FileManager.default.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: held, to: original)
            return .restored
        }
    }

    /// Deletes the held files for good. The record stays in the history.
    /// Give an app's name to leave the rest of the cleaning as it is.
    public func deletePermanently(_ id: UUID, app: String? = nil) throws -> RemovalRecord {
        try update(id, app: app) { _, held in
            try FileManager.default.removeItem(at: held)
            return .deleted
        }
    }

    // MARK: Private

    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private func update(_ id: UUID, app: String?, _ change: (RemovedEntry, URL) throws -> RemovedEntry.Status) throws -> RemovalRecord {
        guard var record = load(id) else { throw Problem("Sweep can’t read this entry in its history") }
        for index in record.entries.indices
        where record.entries[index].status == .held && (app == nil || record.entries[index].app == app) {
            do {
                record.entries[index].status = try change(record.entries[index], heldURL(record.entries[index], in: record))
                record.entries[index].note = nil
            } catch {
                record.entries[index].note = Self.explain(error)
            }
        }
        if record.held.isEmpty { try? FileManager.default.removeItem(at: folder(id).appendingPathComponent("files")) }
        try save(record)
        return record
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }

    private func heldURL(_ entry: RemovedEntry, in record: RemovalRecord) -> URL {
        folder(record.id).appendingPathComponent("files/\(entry.id)").appendingPathComponent(entry.heldName)
    }

    private func load(_ id: UUID) -> RemovalRecord? {
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("record.json")),
              var record = try? JSONDecoder().decode(RemovalRecord.self, from: data), record.id == id else { return nil }
        // Trust the disk over the record, in case Sweep was interrupted halfway.
        for index in record.entries.indices where record.entries[index].status == .held {
            let entry = record.entries[index]
            let held = heldURL(entry, in: record).path
            if Self.exists(held) {
                // Cleaned by an older version, or hidden by macOS until it was moved.
                if entry.personal == nil { record.entries[index].personal = PersonalFiles.find(in: held) }
                continue
            }
            record.entries[index].status = .failed
            record.entries[index].note = Self.exists(entry.originalPath)
                ? "Still in its original place" : "No longer in Sweep’s holding folder"
        }
        return record
    }

    private func save(_ record: RemovalRecord) throws {
        try FileManager.default.createDirectory(at: folder(record.id), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: folder(record.id).appendingPathComponent("record.json"), options: .atomic)
    }

    /// Like `fileExists`, but also true for a link whose target is gone.
    private static func exists(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)) != nil
    }

    private static func explain(_ error: Error) -> String {
        if error is Problem { return error.localizedDescription }
        let cocoa = error as NSError
        let posix = (cocoa.userInfo[NSUnderlyingErrorKey] as? NSError)?.code
        if cocoa.code == NSFileWriteNoPermissionError || posix == Int(EPERM) || posix == Int(EACCES) {
            return "macOS blocked this. Full Disk Access may be needed"
        }
        return cocoa.localizedDescription
    }
}
