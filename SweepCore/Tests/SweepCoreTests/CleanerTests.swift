import XCTest
@testable import SweepCore

/// Works in a temporary folder, never in the real Library.
final class CleanerTests: XCTestCase {
    private var base: URL!
    private var library: URL { base.appendingPathComponent("Library") }
    private var store: RemovalStore { RemovalStore(root: base.appendingPathComponent("Removed")) }
    private var cleaner: Cleaner {
        Cleaner(scanner: LeftoverScanner(locations: [ScanLocation("Test", library.path)]), store: store)
    }
    private let files = FileManager.default
    private let nothingInstalled = Inventory(apps: [])

    override func setUpWithError() throws {
        base = files.temporaryDirectory.appendingPathComponent("SweepCleanTests-" + UUID().uuidString)
        try files.createDirectory(at: library, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path)
        try files.removeItem(at: base)
    }

    @discardableResult
    private func write(_ path: String, _ text: String = "original") throws -> String {
        let url = library.appendingPathComponent(path)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return library.path + "/" + path.split(separator: "/")[0]
    }

    private func read(_ path: String) -> String? {
        try? String(contentsOf: library.appendingPathComponent(path), encoding: .utf8)
    }

    func testCleanAndUndo() throws {
        let folder = try write("com.gone.painter/deep/data.txt")
        let other = try write("com.gone.writer.plist")
        let result = try cleaner.clean([folder], inventory: nothingInstalled)
        let record = try XCTUnwrap(result.record)
        XCTAssertEqual(record.held.map(\.originalPath), [folder])
        XCTAssertFalse(files.fileExists(atPath: folder))
        XCTAssertTrue(files.fileExists(atPath: other), "files that were not chosen stay")
        XCTAssertEqual(result.report.groups.map(\.name), ["writer"])

        let restored = try store.restore(record.id)
        XCTAssertEqual(restored.entries.map(\.status), [.restored])
        XCTAssertEqual(read("com.gone.painter/deep/data.txt"), "original")
        XCTAssertEqual(store.records(), [restored])
    }

    func testUndoNeverOverwrites() throws {
        let path = try write("com.gone.painter.plist")
        let record = try XCTUnwrap(cleaner.clean([path], inventory: nothingInstalled).record)
        try write("com.gone.painter.plist", "newer")
        XCTAssertEqual(try store.restore(record.id).held.count, 1)
        XCTAssertEqual(read("com.gone.painter.plist"), "newer")

        try files.removeItem(atPath: path)
        XCTAssertEqual(try store.restore(record.id).held.count, 0)
        XCTAssertEqual(read("com.gone.painter.plist"), "original")
    }

    func testFilesOfAnAppThatCameBackAreNotTouched() throws {
        let path = try write("com.gone.painter.plist")
        let back = Inventory(apps: [KnownApp(name: "Painter", path: "/Applications/Painter.app", identifiers: ["com.gone.painter"])])
        let result = try cleaner.clean([path], inventory: back)
        XCTAssertNil(result.record)
        XCTAssertEqual(result.noLongerLeftovers, [path])
        XCTAssertEqual(read("com.gone.painter.plist"), "original")
    }

    func testPathsTheScannerDidNotReportAreRefused() throws {
        let apple = try write("com.apple.dock.plist")
        let outside = base.appendingPathComponent("com.gone.document").path
        try Data("mine".utf8).write(to: URL(fileURLWithPath: outside))
        let inner = try write("com.gone.painter/data.txt") + "/data.txt"
        let result = try cleaner.clean([apple, outside, inner], inventory: nothingInstalled)
        XCTAssertNil(result.record)
        for path in [apple, outside, inner] { XCTAssertTrue(files.fileExists(atPath: path), path) }
    }

    func testPermanentDeleteKeepsHistory() throws {
        let path = try write("com.gone.painter.plist")
        let other = try write("com.gone.writer.plist")
        let record = try XCTUnwrap(cleaner.clean([path], inventory: nothingInstalled).record)
        let kept = try XCTUnwrap(cleaner.clean([other], inventory: nothingInstalled).record)
        XCTAssertEqual(try store.deletePermanently(record.id).entries.map(\.status), [.deleted])
        XCTAssertFalse(files.fileExists(atPath: store.root.path + "/\(record.id.uuidString)/files"))
        XCTAssertEqual(try store.restore(record.id).entries.map(\.status), [.deleted], "nothing left to undo")
        XCTAssertEqual(store.records().count, 2)
        XCTAssertEqual(try store.restore(kept.id).entries.map(\.status), [.restored], "other cleanings are unaffected")
    }

    func testLinksAreMovedWithoutTheirTarget() throws {
        let target = base.appendingPathComponent("precious.txt")
        try Data("mine".utf8).write(to: target)
        let link = library.path + "/com.gone.painter"
        try files.createSymbolicLink(atPath: link, withDestinationPath: target.path)
        let record = try XCTUnwrap(cleaner.clean([link], inventory: nothingInstalled).record)
        XCTAssertEqual(record.held.count, 1)
        _ = try store.deletePermanently(record.id)
        XCTAssertTrue(files.fileExists(atPath: target.path))
    }

    func testProtectedFilesAreReportedNotMoved() throws {
        let path = try write("com.gone.painter.plist")
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.path)
        let record = try XCTUnwrap(cleaner.clean([path], inventory: nothingInstalled).record)
        XCTAssertEqual(record.failed.count, 1)
        XCTAssertNotNil(record.failed.first?.note)
        XCTAssertTrue(files.fileExists(atPath: path))
    }

    func testInterruptedCleaningIsReadFromDisk() throws {
        let path = try write("com.gone.painter.plist")
        let record = try XCTUnwrap(cleaner.clean([path], inventory: nothingInstalled).record)
        // As if Sweep stopped after saving the plan but before this file moved.
        let held = store.root.path + "/\(record.id.uuidString)/files/0/com.gone.painter.plist"
        try files.moveItem(atPath: held, toPath: path)
        XCTAssertEqual(store.records().first?.failed.first?.note, "Still in its original place")
        XCTAssertEqual(read("com.gone.painter.plist"), "original")
    }
}
