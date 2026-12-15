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
// Tests for the administrator script. They run the real script on temporary folders without a password.
// Never use AdminShell.system in a test: it would show a real password window.

import XCTest
@testable import SweepCore

// MARK: - Stand-in

extension AdminShell {
    /// For tests that must never ask for a password.
    static let unavailable = AdminShell { _, _ in throw Failed(errorDescription: "No administrator in tests") }
}

// MARK: - Tests

/// Runs the real administrator script in a temporary folder, as an ordinary user.
final class AdminMoveTests: XCTestCase {
    private var base: URL!
    private let files = FileManager.default
    private let plain = AdminShell { try AdminShell.osascript($0, prompt: $1, asAdmin: false) }
    private let refused = AdminShell { _, _ in throw AdminShell.Cancelled() }

    private func store(_ shell: AdminShell) -> RemovalStore {
        RemovalStore(root: base.appendingPathComponent("User/Removed"),
                     systemRoot: base.appendingPathComponent("System/Sweep/Removed"), shell: shell)
    }

    override func setUpWithError() throws {
        // The script refuses folders reached through a link, and the temporary folder is one.
        let folder = try XCTUnwrap(realpath(files.temporaryDirectory.path, nil))
        defer { free(folder) }
        base = URL(fileURLWithPath: String(cString: folder)).appendingPathComponent("SweepAdminTests-" + UUID().uuidString)
        for path in ["System", "Library"] {
            try files.createDirectory(at: base.appendingPathComponent(path), withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws { try files.removeItem(at: base) }

    private func item(_ name: String, admin: Bool = true) throws -> (app: String, item: LeftoverItem) {
        let url = base.appendingPathComponent("Library/" + name)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("original".utf8).write(to: url.appendingPathComponent("data"))
        return ("Painter", LeftoverItem(url: url, location: "", size: 1, modified: nil, confidence: .strong, reason: "",
                                        needsAdmin: admin, personal: []))
    }

    private func isThere(_ path: String) -> Bool { files.fileExists(atPath: base.path + "/" + path) }

    func testHoldAndRestoreWithAwkwardNames() throws {
        let names = ["Painter.app", "it's \"odd\" $(touch x) `y` \\ name", "plain"]
        let items = try [item(names[0]), item(names[1]), item(names[2], admin: false)]
        let record = try store(plain).hold(items, firstIsRequired: true)
        XCTAssertEqual(record.held.count, 3, "\(record.failed.map(\.note))")
        for name in names { XCTAssertFalse(isThere("Library/" + name), name) }
        XCTAssertTrue(isThere("System/Sweep/Removed/\(record.id)/0/Painter.app.held/data"))

        XCTAssertEqual(try store(plain).restore(record.id).entries.map(\.status), [.restored, .restored, .restored])
        for name in names { XCTAssertTrue(isThere("Library/\(name)/data"), name) }
        XCTAssertFalse(isThere("System/Sweep/Removed/\(record.id)"), "nothing stays behind")
    }

    func testSayingNoChangesNothing() throws {
        // The app needs no password here, so it has already moved when the question comes.
        let items = try [item("Painter.app", admin: false), item("helper"), item("settings", admin: false)]
        XCTAssertThrowsError(try store(refused).hold(items, firstIsRequired: true))
        for name in ["Painter.app", "helper", "settings"] { XCTAssertTrue(isThere("Library/\(name)/data"), name) }
        XCTAssertTrue(store(refused).records().isEmpty)

        let record = try store(plain).hold(items)
        XCTAssertThrowsError(try store(refused).restore(record.id))
        XCTAssertThrowsError(try store(refused).deletePermanently(record.id))
        XCTAssertEqual(store(plain).records(), [record])
    }

    func testFilesStayWhenTheAppCannotBeMoved() throws {
        let items = try [item("Painter.app"), item("helper"), item("settings", admin: false)]
        try files.removeItem(at: items[0].item.url)
        let record = try store(plain).hold(items, firstIsRequired: true)
        XCTAssertEqual(record.failed.count, 3)
        XCTAssertEqual(record.entries[0].note, "It is no longer there")
        XCTAssertTrue(isThere("Library/helper/data") && isThere("Library/settings/data"))
    }

    func testRestoreNeverOverwritesOrRedirects() throws {
        let record = try store(plain).hold([item("helper")])
        _ = try item("helper")
        XCTAssertEqual(try store(plain).restore(record.id).entries[0].note, "Something new is already in its place")
        try files.removeItem(at: base.appendingPathComponent("Library/helper"))

        // Another program edits Sweep's history to send the file somewhere else.
        let history = base.appendingPathComponent("User/Removed/\(record.id.uuidString)/record.json")
        let text = try String(contentsOf: history, encoding: .utf8)
        try text.replacingOccurrences(of: "Library\\/helper", with: "System\\/helper").write(to: history, atomically: true, encoding: .utf8)
        XCTAssertEqual(try store(plain).restore(record.id).entries[0].note, "This file did not come from that place")
        XCTAssertFalse(isThere("System/helper"))
    }

    func testLinksAreRefused() throws {
        let items = try [item("real/helper")]
        let real = base.appendingPathComponent("Library/real"), moved = base.appendingPathComponent("Library/elsewhere")
        try files.moveItem(at: real, to: moved)
        try files.createSymbolicLink(at: real, withDestinationURL: moved)
        XCTAssertEqual(try store(plain).hold(items).entries[0].note, "Its folder is missing or is a link")

        // A holding folder that someone else prepared.
        try files.removeItem(at: base.appendingPathComponent("System/Sweep"))
        try files.createSymbolicLink(at: base.appendingPathComponent("System/Sweep"), withDestinationURL: moved)
        let record = try store(plain).hold([item("other")])
        XCTAssertTrue(record.failed.first?.note?.contains("not safe to use") ?? false)
        XCTAssertTrue(isThere("Library/other/data"))
    }

    func testPermanentDelete() throws {
        let record = try store(plain).hold([item("helper"), item("other", admin: false)])
        XCTAssertEqual(try store(plain).deletePermanently(record.id).entries.map(\.status), [.deleted, .deleted])
        XCTAssertFalse(isThere("System/Sweep/Removed/\(record.id)"))
    }

    /// Builds the script for a background service, which the tests can't run, and checks its grammar.
    func testServiceScriptIsValid() throws {
        let move = AdminMove(root: URL(fileURLWithPath: "/Library/Application Support/Sweep/Removed"), record: UUID())
        let items = [AdminMove.Item(id: 0, original: "/Applications/It's.app", heldName: "It's.app.held"),
                     AdminMove.Item(id: 1, original: "/Library/LaunchDaemons/com.a.b.plist", heldName: "com.a.b.plist")]
        for script in [move.hold(items, firstIsRequired: true), move.hold([items[0]], firstIsRequired: true),
                       move.restore(items), move.delete(items)] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-n", "-c", script]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, script)
        }
        XCTAssertTrue(move.hold(items, firstIsRequired: true).contains("launchctl bootout system '/Library/LaunchDaemons/com.a.b.plist'"))
    }
}
