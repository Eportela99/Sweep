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
// The frame around every page: the sidebar on the left and the chosen page on the right.
// To add a page, add a case to Page, give it a symbol, and show its view in the switch below.

import SwiftUI
import SweepCore

// MARK: - Pages

/// The pages in the sidebar. The text is what the person reads.
enum Page: String, CaseIterable, Identifiable {
    case leftovers = "Leftovers"
    case uninstall = "Uninstall"
    case history = "History"

    var id: Self { self }

    /// The SF Symbol (Apple's built-in icons) next to the page's name.
    var symbol: String {
        switch self {
        case .leftovers: return "magnifyingglass"
        case .uninstall: return "xmark.app"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

// MARK: - Main window

/// Sidebar plus the selected page.
struct ContentView: View {
    @EnvironmentObject private var model: ScanModel
    // @State is a value this view owns. When it changes, SwiftUI draws the view again.
    @State var page: Page? = .leftovers

    var body: some View {
        NavigationSplitView {
            // Left side: the list of pages, with the disk access note below it.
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
            // Right side: the page itself.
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

    /// The small number next to a page: apps with leftovers, or cleanings that can still be undone.
    private func count(for page: Page) -> Int {
        switch page {
        case .leftovers: return model.report?.groups.count ?? 0
        case .uninstall: return 0
        case .history: return model.records.filter { !$0.held.isEmpty }.count
        }
    }
}

// MARK: - Disk access note

/// Explains Full Disk Access and opens the right page in System Settings. Shown only while access is off.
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
