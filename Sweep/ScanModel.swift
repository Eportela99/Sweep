import AppKit
import SweepCore

@MainActor
final class ScanModel: ObservableObject {
    @Published private(set) var report: ScanReport?
    @Published private(set) var isScanning = false
    @Published private(set) var step = ""
    @Published private(set) var hasDiskAccess = DiskAccess.isGranted
    @Published var selection: LeftoverGroup.ID?
    /// Paths ticked for cleaning. Nothing is ticked until the person does it.
    @Published private(set) var ticked: Set<String> = []
    @Published private(set) var records: [RemovalRecord] = []
    @Published var isWorking = false
    @Published var notice: Notice?

    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let text: String
        /// A cleaning the person can undo from the message.
        var undo: RemovalRecord.ID?
    }

    var isBusy: Bool { isScanning || isWorking }

    init() { reloadHistory() }

    /// Selects the list of files that were kept, in place of an app.
    static let leftAloneID = "left-alone"

    var selectedGroup: LeftoverGroup? { report?.groups.first { $0.id == selection } }

    func scan() {
        guard !isBusy else { return }
        isScanning = true
        step = "Starting"
        hasDiskAccess = DiskAccess.isGranted
        Task {
            let report = await Task.detached(priority: .userInitiated) {
                LeftoverScanner().scan { text in
                    Task { @MainActor [weak self] in self?.step = text }
                }
            }.value
            show(report)
            isScanning = false
        }
    }

    private func show(_ report: ScanReport) {
        self.report = report
        ticked.formIntersection(report.groups.flatMap(\.items).map(\.url.path))
        if selectedGroup == nil, selection != Self.leftAloneID { selection = report.groups.first?.id }
    }

    // MARK: Choosing

    /// The ticked files, grouped by app, for the confirmation list.
    var tickedGroups: [LeftoverGroup] {
        (report?.groups ?? []).compactMap { $0.filtered { ticked.contains($0.url.path) } }
    }

    func setTicked(_ items: [LeftoverItem], _ on: Bool) {
        let paths = items.filter { !$0.needsAdmin }.map(\.url.path)
        if on { ticked.formUnion(paths) } else { ticked.subtract(paths) }
    }

    // MARK: Cleaning

    func cleanTicked() {
        let paths = ticked
        guard !isBusy, !paths.isEmpty else { return }
        isWorking = true
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { Result { try Cleaner().clean(paths) } }.value
            isWorking = false
            reloadHistory()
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

    func finishUninstall(of app: KnownApp, _ result: CleanResult) {
        reloadHistory()
        if report != nil { show(result.report) }
        var notice = Self.notice(for: result)
        let isGone = result.record?.held.contains { $0.isApp } ?? false
        notice = Notice(title: isGone ? "\(app.name) was uninstalled" : "\(app.name) was not uninstalled",
                        text: notice.text, undo: notice.undo)
        self.notice = notice
    }

    private static func problemLine(_ entry: RemovedEntry) -> String {
        "\((entry.originalPath as NSString).lastPathComponent): \(entry.note ?? "unknown problem")"
    }

    // MARK: History

    func reloadHistory() { records = RemovalStore().records() }

    /// Puts back a whole cleaning, or only one app's files from it.
    func undo(_ id: RemovalRecord.ID, app: String? = nil) {
        change(app, failure: "Some files could not be put back") { try RemovalStore().restore(id, app: app) }
    }

    func deletePermanently(_ id: RemovalRecord.ID, app: String? = nil) {
        change(app, failure: "Some files could not be deleted") { try RemovalStore().deletePermanently(id, app: app) }
    }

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

    func reveal(_ item: LeftoverItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openDiskAccessSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else { return }
        NSWorkspace.shared.open(url)
    }
}
