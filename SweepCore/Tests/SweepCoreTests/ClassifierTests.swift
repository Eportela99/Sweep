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
// Tests for the decisions: which files are kept and which are leftovers.
// Each test sets up made-up apps, asks a question and checks the answer. Run them all with: swift test

import XCTest
@testable import SweepCore

// MARK: - Names

/// Each case comes from a mistake that is easy to make on a real Mac.
final class ClassifierTests: XCTestCase {
    private let classifier = Classifier(inventory: Inventory(apps: [
        KnownApp(name: "Google Chrome", path: "/Applications/Google Chrome.app",
                 identifiers: ["com.google.Chrome", "com.google.Chrome.helper"], teamID: "EQHXZ8M8AV"),
        KnownApp(name: "Brave Browser", path: "/Applications/Brave Browser.app", identifiers: ["com.brave.Browser"]),
        KnownApp(name: "Acme Writer", path: "/Applications/Acme Writer.app", identifiers: ["com.acme.writer"],
                 teamID: "ABCDE12345", appGroups: ["group.com.partner.family"]),
        KnownApp(name: "GitHub Desktop", path: "/Applications/GitHub Desktop.app", identifiers: ["com.github.GitHubClient"]),
        KnownApp(name: "Sketcher", path: "/Users/someone/Projects/Sketcher.app", identifiers: ["com.someone.sketcher"],
                 isInstalled: false),
    ], systemNames: ["familycircled"], toolNames: ["ffmpeg"]))

    private func isSkipped(_ name: String, plain: Bool = true) -> Bool {
        if case .skip = classifier.classify(name, acceptsPlainNames: plain) { return true }
        return false
    }

    private func leftover(_ name: String) -> (name: String, confidence: Confidence)? {
        if case let .leftover(_, owner, confidence, _) = classifier.classify(name) { return (owner, confidence) }
        return nil
    }

    func testFilesOfInstalledAppsAreKept() {
        for name in ["com.google.Chrome.plist", "com.google.Chrome.helper", "Google", "BraveSoftware",
                     "com.acme.writer.savedState", "com.acme.other.plist", "ABCDE12345.shared", "Acme Writer"] {
            XCTAssertTrue(isSkipped(name), name)
        }
    }

    func testDeclaredSharedFoldersAreKept() {
        XCTAssertTrue(isSkipped("group.com.partner.family"))
        XCTAssertNotNil(leftover("group.com.partner.unrelated"))
    }

    func testIdentifierNamingAnInstalledAppIsKept() {
        let inventory = Inventory(apps: [
            KnownApp(name: "Webex", path: "/Applications/Webex.app", identifiers: ["Cisco-Systems.Spark"], teamID: "DE8Y96K9QP"),
            KnownApp(name: "Launcher", path: "/Library/Launcher.app", identifiers: ["com.sidebrand.launcher"],
                     teamID: "DE8Y96K9QP", isInstalled: false),
        ])
        for name in ["group.com.cisco.webex.meetings", "com.sidebrand.service.plist", "Sidebrand"] {
            guard case .skip = Classifier(inventory: inventory).classify(name) else { return XCTFail(name) }
        }
    }

    func testSystemFilesAreKept() {
        for name in ["com.apple.dock.plist", "group.com.apple.notes", "243LU875E5.groups.com.apple.podcasts",
                     "familycircled.plist", "Logic", "GarageBand", "default.store-shm", ".GlobalPreferences.plist"] {
            XCTAssertTrue(isSkipped(name), name)
        }
    }

    func testSharedPartsAndToolsAreKept() {
        for name in ["io.sentry", "com.amplitude.storage.x.plist", "ffmpeg", "pip", "Homebrew"] {
            XCTAssertTrue(isSkipped(name), name)
        }
    }

    func testIdentifierWithoutAnAppIsStrong() {
        XCTAssertEqual(leftover("com.gone.painter.plist")?.confidence, .strong)
        XCTAssertEqual(leftover("com.gone.painter.helper")?.name, "painter")
        XCTAssertEqual(leftover("com.gone.painter.01234567-89AB-CDEF-0123-456789ABCDEF.plist")?.name, "painter")
    }

    func testSharedHostingNamesDoNotLinkDevelopers() {
        XCTAssertEqual(leftover("com.github.stranger.tool")?.confidence, .strong)
    }

    func testPlainNameNeedsACheck() {
        XCTAssertEqual(leftover("PhotoBox")?.confidence, .check)
        XCTAssertTrue(isSkipped("PhotoBox", plain: false))
    }

    func testCopyElsewhereNeedsACheck() {
        XCTAssertEqual(leftover("com.someone.sketcher.plist")?.confidence, .check)
        XCTAssertEqual(leftover("Sketcher")?.confidence, .check)
    }

    func testSweepDoesNotHideItsDevelopersOtherApps() {
        let classifier = Classifier(inventory: Inventory(apps: [
            KnownApp(name: "Sweep", path: "/Applications/Sweep.app", identifiers: ["com.elportela.Sweep"], teamID: "ABCDE12345"),
        ]))
        XCTAssertEqual(classifier.classify("com.elportela.Sweep.plist"), .skip("Used by Sweep"))
        for name in ["com.elportela.Painter.plist", "ABCDE12345.com.elportela.Painter"] {
            guard case .leftover = classifier.classify(name) else { return XCTFail(name) }
        }
    }

    func testVendorFilesWithOddNames() {
        for name in ["NGL", "CSXS", ".ACCC_Lock", "com.adobe.Photoshop.plist", "Adobe Camera Raw Prefs"] {
            XCTAssertEqual(leftover(name)?.name, "Adobe", name)
        }
        XCTAssertEqual(leftover("warp.log.old.2")?.name, "Warp")
        XCTAssertEqual(leftover("2BBY89MBSN.dev.warp")?.name, "Warp")
    }

    func testVendorFilesAreKeptWhileOneOfItsAppsRemains() {
        let withAdobe = Classifier(inventory: Inventory(apps: [
            KnownApp(name: "Acrobat", path: "/Applications/Acrobat.app", identifiers: ["com.adobe.Reader"]),
        ]))
        XCTAssertEqual(withAdobe.classify("NGL"), .skip("Used by Acrobat"))
    }

    func testAnonymousContainersAreNotGuessed() {
        XCTAssertEqual(classifier.classify("ABCDEF01-2345-6789-ABCD-EF0123456789"), .unidentified)
    }
}

// MARK: - Folders

final class ScannerTests: XCTestCase {
    private var folder: URL!

    // Runs before each test: makes an empty temporary folder.
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("SweepTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("LaunchAgents"), withIntermediateDirectories: true)
    }

    // Runs after each test: removes it again.
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func write(_ path: String, _ data: Data = Data(repeating: 1, count: 5000)) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    private func scan(_ path: String = "", apps: [KnownApp] = []) -> ScanReport {
        let target = path.isEmpty ? folder.path : folder.appendingPathComponent(path).path
        return LeftoverScanner(locations: [ScanLocation("Test", target)]).scan(inventory: Inventory(apps: apps))
    }

    func testGroupsAndMeasures() throws {
        try write("com.gone.painter/data.bin")
        try write("com.gone.painter.plist")
        let report = scan()
        XCTAssertEqual(report.groups.map(\.name), ["painter"])
        XCTAssertEqual(report.groups.first?.items.count, 2)
        XCTAssertGreaterThanOrEqual(report.totalSize, 10_000)
    }

    func testBrowserLinkFoldersAreNotLeftovers() throws {
        try write("Vivaldi/NativeMessagingHosts/com.vault.json")
        XCTAssertTrue(scan().groups.isEmpty)
    }

    func testFolderSignedByAnInstalledDeveloperIsKept() throws {
        try write("Mystery/Helper.app/file")
        let helper = KnownApp(name: "Helper", path: folder.path + "/Mystery/Helper.app", identifiers: [], teamID: "ABCDE12345", isInstalled: false)
        let main = KnownApp(name: "Main", path: "/Applications/Main.app", identifiers: ["com.main.app"], teamID: "ABCDE12345")
        XCTAssertTrue(scan(apps: [helper, main]).groups.isEmpty)
        XCTAssertFalse(scan(apps: [main]).groups.isEmpty)
    }

    func testStartupItems() throws {
        for (name, program) in [("com.gone.a", "/no/such/program"), ("com.still.b", "/bin/ls")] {
            let plist = try PropertyListSerialization.data(fromPropertyList: ["Program": program], format: .xml, options: 0)
            try write("LaunchAgents/\(name).plist", plist)
        }
        let report = scan("LaunchAgents")
        XCTAssertEqual(report.groups.first { $0.name == "a" }?.confidence, .strong)
        XCTAssertEqual(report.groups.first { $0.name == "b" }?.confidence, .check)
    }
}
