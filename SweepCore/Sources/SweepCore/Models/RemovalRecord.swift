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
    /// Held in the administrator's folder, so moving it again needs a password.
    public internal(set) var admin: Bool?

    public var needsAdmin: Bool { admin ?? false }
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
