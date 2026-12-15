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
// Tests for finding an app's files and removing them, with made-up apps in a temporary folder.

import XCTest
@testable import SweepCore

/// Works in a temporary folder, with made-up apps.
final class UninstallerTests: XCTestCase {
    private var base: URL!
    private let files = FileManager.default
    private var library: String { base.path + "/Library" }
    private var store: RemovalStore {
        RemovalStore(root: base.appendingPathComponent("Removed"), systemRoot: base.appendingPathComponent("System/Removed"), shell: .unavailable)
    }
    private var uninstaller: Uninstaller {
        var value = Uninstaller(scanner: LeftoverScanner(locations: [ScanLocation("Test", library)]), store: store)
        value.home = base.path
        return value
    }

    private func app(_ name: String, _ id: String, team: String? = nil) -> KnownApp {
        KnownApp(name: name, path: base.path + "/Applications/\(name).app", identifiers: [id], executable: name, teamID: team)
    }
    private var painter: KnownApp { app("Painter", "com.acme.painter", team: "ABCDE12345") }
    private var writer: KnownApp { app("Scribe", "com.acme.scribe", team: "ABCDE12345") }

    // Runs before each test: makes two small pretend apps with files.
    override func setUpWithError() throws {
        base = files.temporaryDirectory.appendingPathComponent("SweepUninstallTests-" + UUID().uuidString)
        for path in ["Applications/Painter.app/Contents/MacOS/Painter", "Applications/Scribe.app/Contents/MacOS/Scribe",
                     "Library/com.acme.painter.plist", "Library/Painter/cache.db", "Library/com.acme.painter.saves/SaveData/one.bin",
                     "Library/com.acme.shared.plist", "Library/com.acme.scribe.plist", "Library/com.gone.other.plist"] {
            let url = base.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("original".utf8).write(to: url)
        }
    }

    // Runs after each test: removes everything again.
    override func tearDownWithError() throws {
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: base.path + "/Applications")
        try files.removeItem(at: base)
    }

    private func names(_ plan: UninstallPlan) -> [String] { plan.files.map(\.url.lastPathComponent).sorted() }

    func testPlanLeavesOutWhatOthersUse() {
        let both = uninstaller.plan(for: painter, inventory: Inventory(apps: [painter, writer]))
        XCTAssertEqual(names(both), ["Painter", "com.acme.painter.plist", "com.acme.painter.saves"],
                       "shared developer files and older leftovers are not part of this app")
        let alone = uninstaller.plan(for: painter, inventory: Inventory(apps: [painter]))
        XCTAssertTrue(names(alone).contains("com.acme.shared.plist"))
        XCTAssertFalse(alone.suggested.contains(library + "/com.acme.shared.plist"), "only the developer matches")
    }

    func testOnlySureAndReplaceableFilesAreSuggested() {
        let plan = uninstaller.plan(for: painter, inventory: Inventory(apps: [painter, writer]))
        XCTAssertEqual(plan.suggested, [library + "/Painter", library + "/com.acme.painter.plist"])
    }

    func testSecondCopyKeepsTheFiles() {
        var copy = painter
        copy.path = base.path + "/Applications/Old/Painter.app"
        XCTAssertEqual(names(uninstaller.plan(for: painter, inventory: Inventory(apps: [painter, copy]))), [])
    }

    func testUninstallAndUndo() throws {
        let inventory = Inventory(apps: [painter, writer])
        let chosen: Set = [library + "/com.acme.painter.plist", library + "/com.acme.scribe.plist"]
        let result = try uninstaller.uninstall(painter, files: chosen, inventory: inventory, isRunning: false)
        let record = try XCTUnwrap(result.record)
        XCTAssertEqual(record.held.map(\.originalPath), [painter.path, library + "/com.acme.painter.plist"])
        XCTAssertEqual(result.noLongerLeftovers, [library + "/com.acme.scribe.plist"], "another app's file is refused")
        XCTAssertFalse(files.fileExists(atPath: painter.path))
        XCTAssertTrue(files.fileExists(atPath: writer.path))
        XCTAssertTrue(files.fileExists(atPath: library + "/Painter"), "files that were not chosen stay")

        XCTAssertEqual(try store.restore(record.id).held.count, 0)
        XCTAssertTrue(files.fileExists(atPath: painter.path + "/Contents/MacOS/Painter"))
    }

    func testRefusals() throws {
        let inventory = Inventory(apps: [painter])
        XCTAssertThrowsError(try uninstaller.uninstall(painter, files: [], inventory: inventory, isRunning: true))
        XCTAssertThrowsError(try uninstaller.uninstall(writer, files: [], inventory: inventory, isRunning: false))
        XCTAssertTrue(files.fileExists(atPath: painter.path))
        XCTAssertTrue(store.records().isEmpty)
    }

    func testFilesStayWhenTheAppCannotBeMoved() throws {
        let item = { (path: String) in
            LeftoverItem(url: URL(fileURLWithPath: path), location: "", size: 1, modified: nil, confidence: .strong,
                         reason: "", needsAdmin: false, personal: [])
        }
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: base.path + "/Applications")
        let settings = library + "/com.acme.painter.plist"
        let record = try store.hold([painter.path, settings].map { (app: "Painter", item: item($0)) }, firstIsRequired: true)
        XCTAssertEqual(record.failed.count, 2)
        XCTAssertTrue(files.fileExists(atPath: settings))
    }

    func testUninstallerHelperCheck() throws {
        let own = base.appendingPathComponent("Remove Painter.app")
        try files.createDirectory(at: own.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        func isOff(loaded: Bool) -> Bool { SystemParts.isHelperOff(for: own, services: base.path + "/Library") { _ in loaded } }
        func declare(_ helper: String) throws {
            try PropertyListSerialization.data(fromPropertyList: ["SMPrivilegedExecutables": [helper: "rule"]], format: .xml, options: 0)
                .write(to: own.appendingPathComponent("Contents/Info.plist"))
        }
        XCTAssertFalse(isOff(loaded: false), "needs no helper")
        try declare("com.acme.painter")
        XCTAssertTrue(isOff(loaded: false))
        XCTAssertFalse(isOff(loaded: true))
        try declare("com.acme.notinstalled")
        XCTAssertFalse(isOff(loaded: false), "the uninstaller will install it")
    }

    func testChoices() {
        var outside = writer
        outside.path = "/Somewhere/Scribe.app"
        let list = [painter, outside, app("Pages", "com.apple.Pages"), app("Sweep", "com.elportela.Sweep")]
        XCTAssertEqual(Uninstaller.choices(in: Inventory(apps: list), home: base.path).map(\.name), ["Painter"])
    }
}
