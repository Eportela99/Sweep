import AppKit
import SweepCore

@MainActor
final class ScanModel: ObservableObject {
    @Published private(set) var report: ScanReport?
    @Published private(set) var isScanning = false
    @Published private(set) var step = ""
    @Published private(set) var hasDiskAccess = DiskAccess.isGranted
    @Published var selection: LeftoverGroup.ID?

    /// Selects the list of files that were kept, in place of an app.
    static let leftAloneID = "left-alone"

    var selectedGroup: LeftoverGroup? { report?.groups.first { $0.id == selection } }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        step = "Starting"
        hasDiskAccess = DiskAccess.isGranted
        Task {
            let report = await Task.detached(priority: .userInitiated) {
                LeftoverScanner().scan { text in
                    Task { @MainActor [weak self] in self?.step = text }
                }
            }.value
            self.report = report
            if selectedGroup == nil, selection != Self.leftAloneID { selection = report.groups.first?.id }
            isScanning = false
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
