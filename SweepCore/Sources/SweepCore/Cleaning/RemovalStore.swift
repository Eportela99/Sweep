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
// The holding folder behind Undo and History. Cleaned files are moved here instead of being deleted.
// Rule for this file: save the plan before moving anything, and never overwrite.

import Foundation

// MARK: - Folders and setup

/// Holds cleaned files until they are put back or deleted for good, and remembers both.
///
/// Layout: `<root>/<record id>/record.json` and `<root>/<record id>/files/<entry id>/<original name>`,
/// with `.held` added to the name of an app. Files that need an administrator are in `systemRoot` instead,
/// laid out as `AdminMove` describes.
public struct RemovalStore: Sendable {
    public let root: URL
    let systemRoot: URL
    let shell: AdminShell

    public init() {
        self.init(root: Self.standardRoot, systemRoot: Self.systemFolder.appendingPathComponent("Removed"), shell: .system)
    }

    /// No defaults on purpose: a test that forgot one would ask for a real password.
    init(root: URL, systemRoot: URL, shell: AdminShell) {
        self.root = root
        self.systemRoot = systemRoot
        self.shell = shell
    }

    /// Sweep's own folders. The scanner never reports them.
    static let systemFolder = URL(fileURLWithPath: "/Library/Application Support/Sweep")
    public static var ownFolder: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Sweep")
    }
    public static var standardRoot: URL { ownFolder.appendingPathComponent("Removed") }

    // MARK: Reading the history

    /// Newest first. A record that can't be read is left on disk and not listed.
    public func records() -> [RemovalRecord] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap { UUID(uuidString: $0) }.compactMap(load).sorted { $0.date > $1.date }
    }

    // MARK: Moving files out

    /// Moves items into the holding folder. The plan is saved before the first file moves,
    /// so an interrupted cleaning can still be undone.
    /// With `firstIsRequired`, the rest stays put when the first item can't be moved.
    /// Throws, with everything back in place, when a needed password is not given.
    func hold(_ items: [(app: String, item: LeftoverItem)], firstIsRequired: Bool = false) throws -> RemovalRecord {
        var record = RemovalRecord(id: UUID(), date: Date(), entries: items.enumerated().map { index, pair in
            RemovedEntry(id: index, app: pair.app, originalPath: pair.item.url.path, size: pair.item.size, status: .held,
                         personal: pair.item.size == nil ? nil : pair.item.personal, admin: pair.item.needsAdmin)
        })
        try save(record)
        let agents = LaunchAgents.stop(record.entries.map(\.originalPath))
        // Whatever could not be moved goes back to work.
        defer { LaunchAgents.start(agents) }

        // Moves one ordinary file. A problem is noted on that file and the others carry on.
        func move(_ index: Int) {
            let entry = record.entries[index], target = heldURL(entry, in: record)
            do {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(atPath: entry.originalPath, toPath: target.path)
            } catch { fail(&record.entries[index], Self.explain(error)) }
        }
        // When an app can't be moved, its files must stay too, or the app would lose its settings.
        func stopIfFirstFailed() -> Bool {
            guard firstIsRequired, let first = record.entries.first, first.status == .failed else { return false }
            for index in record.entries.indices.dropFirst() {
                fail(&record.entries[index], "Not moved, because \(first.name) could not be moved")
            }
            return true
        }

        // An app goes before its files. Otherwise the password comes first, so saying no changes nothing.
        let appFirst = firstIsRequired && record.entries.first?.needsAdmin == false
        if appFirst { move(0) }
        if !stopIfFirstFailed() {
            let admin = record.entries.indices.filter { record.entries[$0].needsAdmin }
            if !admin.isEmpty {
                do {
                    let isFirst = firstIsRequired && admin.first == 0
                    try runAsAdmin(&record, admin, .held, "Sweep needs your password to move \(admin.count == 1 ? "1 item" : "\(admin.count) items") that belong to the system.") {
                        $0.hold($1, firstIsRequired: isFirst)
                    }
                } catch let cancelled as AdminShell.Cancelled {
                    if appFirst {
                        let app = record.entries[0]
                        try FileManager.default.moveItem(at: heldURL(app, in: record), to: URL(fileURLWithPath: app.originalPath))
                    }
                    try FileManager.default.removeItem(at: folder(record.id))
                    throw cancelled
                }
            }
            if !stopIfFirstFailed() {
                for index in record.entries.indices where !record.entries[index].needsAdmin && !(appFirst && index == 0) { move(index) }
            }
        }
        try save(record)
        return record
    }

    // MARK: Undo and permanent delete

    /// Puts files back where they were. Never overwrites: a file whose place is taken stays held.
    /// Give an app's name to leave the rest of the cleaning as it is.
    public func restore(_ id: UUID, app: String? = nil) throws -> RemovalRecord {
        let record = try update(id, app: app, .restored, prompt: "Sweep needs your password to put back files that belong to the system.",
                                admin: { $0.restore($1) }) { entry, held in
            let original = URL(fileURLWithPath: entry.originalPath)
            if Self.exists(original.path) { throw Problem("Something new is already in its place") }
            try FileManager.default.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: held, to: original)
        }
        LaunchAgents.start(record.entries.filter { $0.status == .restored && (app == nil || $0.app == app) }.map(\.originalPath))
        return record
    }

    /// Deletes the held files for good. The record stays in the history.
    /// Give an app's name to leave the rest of the cleaning as it is.
    public func deletePermanently(_ id: UUID, app: String? = nil) throws -> RemovalRecord {
        try update(id, app: app, .deleted, prompt: "Sweep needs your password to permanently delete files that belong to the system.",
                   admin: { $0.delete($1) }) { _, held in try FileManager.default.removeItem(at: held) }
    }

    // MARK: Shared steps

    /// An error with a message the person can read.
    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// Marks a file as not moved, with the reason.
    private func fail(_ entry: inout RemovedEntry, _ note: String) {
        entry.status = .failed
        entry.note = note
    }

    /// Applies one change to held files. The password comes first, so saying no changes nothing.
    private func update(_ id: UUID, app: String?, _ status: RemovedEntry.Status, prompt: String,
                        admin script: (AdminMove, [AdminMove.Item]) -> String,
                        _ change: (RemovedEntry, URL) throws -> Void) throws -> RemovalRecord {
        guard var record = load(id) else { throw Problem("Sweep can’t read this entry in its history") }
        let chosen = record.entries.indices.filter {
            record.entries[$0].status == .held && (app == nil || record.entries[$0].app == app)
        }
        let admin = chosen.filter { record.entries[$0].needsAdmin }
        if !admin.isEmpty { try runAsAdmin(&record, admin, status, prompt, script) }
        for index in chosen where !record.entries[index].needsAdmin {
            do {
                try change(record.entries[index], heldURL(record.entries[index], in: record))
                record.entries[index].status = status
                record.entries[index].note = nil
            } catch {
                record.entries[index].note = Self.explain(error)
            }
        }
        if !record.held.contains(where: { !$0.needsAdmin }) {
            try? FileManager.default.removeItem(at: folder(id).appendingPathComponent("files"))
        }
        try save(record)
        return record
    }

    /// Asks for the password once for all of `indices`, then notes how each one went.
    private func runAsAdmin(_ record: inout RemovalRecord, _ indices: [Int], _ status: RemovedEntry.Status, _ prompt: String,
                            _ script: (AdminMove, [AdminMove.Item]) -> String) throws {
        let items = indices.map { index in
            let entry = record.entries[index]
            return AdminMove.Item(id: entry.id, original: entry.originalPath, heldName: entry.heldName)
        }
        var answers: [Int: String?] = [:], general = "Sweep could not finish this"
        do {
            answers = AdminMove.answers(try shell.run(script(AdminMove(root: systemRoot, record: record.id), items), prompt))
        } catch let cancelled as AdminShell.Cancelled {
            throw cancelled
        } catch { general = error.localizedDescription }
        for index in indices {
            let answer = answers[record.entries[index].id] ?? .some(general)
            if let problem = answer {
                let note = problem.contains("Operation not permitted") ? Self.blockedNote : problem
                // A file that was not taken has failed. One that could not be put back or deleted is still held.
                if status == .held { fail(&record.entries[index], note) } else { record.entries[index].note = note }
            } else {
                record.entries[index].status = status
                record.entries[index].note = nil
            }
        }
    }

    // MARK: Files on disk

    /// Where one cleaning is kept.
    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }

    /// Where one held file is, in the person's folder or the administrator's.
    private func heldURL(_ entry: RemovedEntry, in record: RemovalRecord) -> URL {
        let parent = entry.needsAdmin ? systemRoot.appendingPathComponent("\(record.id.uuidString)/\(entry.id)")
            : folder(record.id).appendingPathComponent("files/\(entry.id)")
        return parent.appendingPathComponent(entry.heldName)
    }

    /// Reads one record from disk and checks it against the files that are really there.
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

    /// Writes one record. "Atomic" means the old file is replaced only once the new one is complete.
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

    /// Turns a system error into a sentence the person can use.
    private static func explain(_ error: Error) -> String {
        if error is Problem { return error.localizedDescription }
        let cocoa = error as NSError
        let posix = (cocoa.userInfo[NSUnderlyingErrorKey] as? NSError)?.code
        if cocoa.code == NSFileWriteNoPermissionError || posix == Int(EPERM) || posix == Int(EACCES) {
            return blockedNote
        }
        return cocoa.localizedDescription
    }

    private static let blockedNote = "macOS blocked this. Full Disk Access may be needed"
}
