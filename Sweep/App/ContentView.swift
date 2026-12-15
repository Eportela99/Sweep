import SwiftUI
import SweepCore

enum Page: String, CaseIterable, Identifiable {
    case leftovers = "Leftovers"
    case uninstall = "Uninstall"
    case history = "History"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .leftovers: return "magnifyingglass"
        case .uninstall: return "xmark.app"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: ScanModel
    @State var page: Page? = .leftovers

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { page in
                Label(page.rawValue, systemImage: page.symbol)
                    .badge(count(for: page))
                    .padding(.vertical, 3)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom) {
                if !model.hasDiskAccess { DiskAccessCard().padding(10) }
            }
        } detail: {
            Group {
                switch page ?? .leftovers {
                case .leftovers: LeftoversView()
                case .uninstall: UninstallView()
                case .history: HistoryView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle((page ?? .leftovers).rawValue)
        }
        .tint(.brand)
        .modifier(NoticeAlert())
        // The person may be coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshDiskAccess()
        }
    }

    private func count(for page: Page) -> Int {
        switch page {
        case .leftovers: return model.report?.groups.count ?? 0
        case .uninstall: return 0
        case .history: return model.records.filter { !$0.held.isEmpty }.count
        }
    }
}

private struct DiskAccessCard: View {
    @EnvironmentObject private var model: ScanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Some folders are hidden", systemImage: "lock.fill").font(.callout.weight(.medium))
            Text("Full Disk Access lets Sweep check everything.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            Button("Open Settings") { model.openDiskAccessSettings() }.controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
