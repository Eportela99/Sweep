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
// The app's memory and its link to SweepCore. Views show what is stored here and call its functions. The real work
// is done by SweepCore.
// Slow work runs in the background (Task.detached) so the window never freezes, and the result comes back here to
// be shown.

import AppKit
import SweepCore

/// Holds the scan result, what is ticked, the history and the message on screen.
/// @MainActor means everything here runs on the main thread, which is the only one allowed to change the window.
@MainActor
final class ScanModel: ObservableObject {
    // MARK: What the views show

    // @Published tells SwiftUI to redraw when a value changes. private(set) means only this file may change it.
    @Published private(set) var report: ScanReport?
    @Published private(set) var isScanning = false
    @Published private(set) var step = ""
    @Published private(set) var hasDiskAccess = DiskAccess.isGranted
    /// Paths ticked for cleaning. Nothing is ticked until the person does it.
    @Published private(set) var ticked: Set<String> = []
    @Published private(set) var records: [RemovalRecord] = []
    @Published var isWorking = false
    @Published var notice: Notice?

    /// A message box: title, text and, after a cleaning, an Undo button.
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let text: String
        /// A cleaning the person can undo from the message.
        var undo: RemovalRecord.ID?
    }

    /// True while anything runs. Buttons use it to switch themselves off.
    var isBusy: Bool { isScanning || isWorking }

    init() { reloadHistory() }

    // MARK: Scanning

    /// Starts a scan in the background and shows progress as text.
    func scan() {
        guard !isBusy else { return }
        isScanning = true
        step = "Starting"
        refreshDiskAccess()
        Task {
            let report = await Task.detached(priority: .userInitiated) {
                LeftoverScanner().scan { text in
                    // Progress arrives from the background, so it hops back to the main thread before changing the
                    // screen.
                    Task { @MainActor [weak self] in self?.step = text }
                }
            }.value
            show(report)
            isScanning = false
        }
    }

    /// Stores a new result and unticks files that are no longer in it.
    private func show(_ report: ScanReport) {
        self.report = report
        ticked.formIntersection(report.groups.flatMap(\.items).map(\.url.path))
    }

    // MARK: Choosing

    /// The ticked files, grouped by app, for the confirmation list.
    var tickedGroups: [LeftoverGroup] {
        (report?.groups ?? []).compactMap { $0.filtered { ticked.contains($0.url.path) } }
    }

    /// Ticks or unticks a group of files.
    func setTicked(_ items: [LeftoverItem], _ on: Bool) {
        let paths = items.map(\.url.path)
        if on { ticked.formUnion(paths) } else { ticked.subtract(paths) }
    }

    // MARK: Cleaning

    /// Cleans everything that is ticked. Called only after the person confirmed the list.
    func cleanTicked() {
        let paths = ticked
        guard !isBusy, !paths.isEmpty else { return }
        isWorking = true
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { Result { try Cleaner().clean(paths) } }.value
            isWorking = false
            reloadHistory()
            // Result holds either a success or an error, so both must be handled here.
            switch outcome {
            case .failure(let error):
                notice = Notice(title: "Nothing was cleaned", text: error.localizedDescription)
            case .success(let result):
                show(result.report)
                ticked = []
                notice = Self.notice(for: result)
            }
        }
    }

    /// Writes the message after a cleaning: what moved, what didn't and why.
    private static func notice(for result: CleanResult) -> Notice {
        let moved = result.record?.held ?? [], failed = result.record?.failed ?? []
        var lines: [String] = []
        if !moved.isEmpty { lines.append("You can undo this now, or later from History. Delete them there to free the space.") }
        if !failed.isEmpty { lines.append("Not moved:\n" + failed.map(problemLine).joined(separator: "\n")) }
        if !result.noLongerLeftovers.isEmpty {
            lines.append("Left alone because they are gone or in use again:\n"
                + result.noLongerLeftovers.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n"))
        }
        return Notice(title: moved.isEmpty ? "Nothing was cleaned" : "Cleaned \(itemCountText(moved.count))",
                      text: lines.joined(separator: "\n\n"), undo: moved.isEmpty ? nil : result.record?.id)
    }

    /// Does the same after an uninstall, with the app's name in the title. Called by UninstallModel.
    func finishUninstall(of app: KnownApp, _ result: CleanResult) {
        reloadHistory()
        if report != nil { show(result.report) }
        var notice = Self.notice(for: result)
        let isGone = result.record?.held.contains { $0.isApp } ?? false
        notice = Notice(title: isGone ? "\(app.name) was uninstalled" : "\(app.name) was not uninstalled",
                        text: notice.text, undo: notice.undo)
        self.notice = notice
    }

    /// One line of the message: the file's name and what went wrong.
    private static func problemLine(_ entry: RemovedEntry) -> String {
        "\((entry.originalPath as NSString).lastPathComponent): \(entry.note ?? "unknown problem")"
    }

    // MARK: History

    /// Reads past cleanings from disk again.
    func reloadHistory() { records = RemovalStore().records() }

    /// Puts back a whole cleaning, or only one app's files from it.
    func undo(_ id: RemovalRecord.ID, app: String? = nil) {
        change(app, failure: "Some files could not be put back") { try RemovalStore().restore(id, app: app) }
    }

    /// Deletes held files for good. This is the only action that can't be undone.
    func deletePermanently(_ id: RemovalRecord.ID, app: String? = nil) {
        change(app, failure: "Some files could not be deleted") { try RemovalStore().deletePermanently(id, app: app) }
    }

    /// Shared by undo and delete: runs the work in the background, reloads the history and reports problems.
    private func change(_ app: String?, failure: String, _ work: @escaping @Sendable () throws -> RemovalRecord) {
        guard !isBusy else { return }
        isWorking = true
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { Result { try work() } }.value
            isWorking = false
            reloadHistory()
            switch outcome {
            case .failure(let error):
                notice = Notice(title: failure, text: error.localizedDescription)
            case .success(let whole):
                let record = app.map { whole.only(app: $0) } ?? whole
                if !record.held.isEmpty {
                    notice = Notice(title: failure, text: record.held.map(Self.problemLine).joined(separator: "\n"))
                }
                // Files that were put back should show up in the list again.
                if report != nil, record.entries.contains(where: { $0.status == .restored }) { scan() }
            }
        }
    }

    // MARK: Finder and System Settings

    /// Shows a file in Finder.
    func reveal(_ item: LeftoverItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    /// Checks again whether Full Disk Access is on.
    func refreshDiskAccess() { hasDiskAccess = DiskAccess.isGranted }

    /// Opens the Full Disk Access page in System Settings.
    func openDiskAccessSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else { return }
        NSWorkspace.shared.open(url)
    }
}
