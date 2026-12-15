import SwiftUI
import SweepCore

struct ContentView: View {
    @EnvironmentObject private var model: ScanModel
    @State private var showsHistory = false
    @State private var mode = Mode.leftovers

    private enum Mode: String, CaseIterable {
        case leftovers = "Leftovers"
        case uninstall = "Uninstall"
    }

    var body: some View {
        Group {
            if mode == .uninstall {
                UninstallView()
            } else if let report = model.report {
                ResultsView(report: report)
            } else {
                StartView()
            }
        }
        .sheet(isPresented: $showsHistory) { HistoryView() }
        // The History sheet shows its own messages while it is open.
        .modifier(NoticeAlert(isActive: !showsHistory))
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showsHistory = true } label: { Label("History", systemImage: "clock.arrow.circlepath") }
                    .help("See what was cleaned, undo it, or delete it for good")
            }
            if mode == .leftovers, model.report != nil {
                ToolbarItem(placement: .primaryAction) {
                    if model.isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { model.scan() } label: { Label("Scan Again", systemImage: "arrow.clockwise") }
                            .help("Scan again")
                    }
                }
            }
        }
    }
}

private struct StartView: View {
    @EnvironmentObject private var model: ScanModel

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text("Find what deleted apps left behind").font(.title2.bold())
            Text("Sweep compares the files in your Library folders with the apps on this Mac. You choose what to clean, and you can undo it.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 400)
            if model.isScanning {
                ProgressView()
                Text(model.step).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            } else {
                Button("Scan for Leftovers") { model.scan() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                if !model.hasDiskAccess { DiskAccessNote().frame(maxWidth: 460) }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DiskAccessNote: View {
    @EnvironmentObject private var model: ScanModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "lock").foregroundStyle(.secondary).accessibilityHidden(true)
            Text("macOS hides some folders from Sweep. Turn on Full Disk Access to check everything.")
                .font(.callout)
                .lineLimit(3)
                .frame(minWidth: 200, alignment: .leading)
            Spacer(minLength: 0)
            Button("Open Settings") { model.openDiskAccessSettings() }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ResultsView: View {
    @EnvironmentObject private var model: ScanModel
    let report: ScanReport
    @State private var isConfirming = false

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selection) {
                section("Strong match", .strong)
                section("Check this", .check)
                Section("Not listed as leftovers") {
                    HStack {
                        Text("Left alone")
                        Spacer()
                        Text("\(report.reviewableSkips.count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .tag(ScanModel.leftAloneID)
                }
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 270)
            .safeAreaInset(edge: .bottom) {
                Text("\(report.itemCount) items, \(sizeText(report.totalSize))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        } detail: {
            VStack(spacing: 0) {
                if !model.hasDiskAccess { DiskAccessNote().padding([.horizontal, .top], 16) }
                if model.selection == ScanModel.leftAloneID {
                    LeftAloneView(entries: report.reviewableSkips)
                } else if let group = model.selectedGroup {
                    GroupView(group: group)
                } else {
                    Text(report.groups.isEmpty ? "No leftovers found" : "Select an app to see its files")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                cleanBar
            }
        }
        .sheet(isPresented: $isConfirming) { ConfirmView(groups: model.tickedGroups) }
    }

    private var cleanBar: some View {
        let items = model.tickedGroups.flatMap(\.items)
        return HStack {
            Text(items.isEmpty ? "Tick the files you want to clean" : "\(itemCountText(items.count)) selected, \(totalText(items))")
                .foregroundStyle(.secondary)
            Spacer()
            if !items.isEmpty { Button("Clear Selection") { model.setTicked(items, false) } }
            Button("Clean…") { isConfirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(items.isEmpty)
        }
        .disabled(model.isBusy)
        .padding(12)
    }

    @ViewBuilder
    private func section(_ title: String, _ confidence: Confidence) -> some View {
        let groups = report.groups.filter { $0.confidence == confidence }
        if !groups.isEmpty {
            Section(title) {
                ForEach(groups) { group in
                    HStack {
                        Text(group.name).lineLimit(1)
                        if !group.personal.isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .help("Contains \(PersonalFiles.describe(group.personal))")
                                .accessibilityLabel("Contains \(PersonalFiles.describe(group.personal))")
                        }
                        if group.items.contains(where: { model.ticked.contains($0.url.path) }) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
                                .accessibilityLabel("Has selected files")
                        }
                        Spacer()
                        Text(groupSizeText(group)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .tag(group.id)
                }
            }
        }
    }
}

private struct LeftAloneView: View {
    let entries: [SkippedEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Left alone").font(.title2.bold())
                Text("Sweep thinks something on this Mac still uses these. Files that belong to macOS are not shown.")
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            List(entries, id: \.self) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text((entry.path as NSString).lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text("\(entry.reason), in \(((entry.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct GroupView: View {
    @EnvironmentObject private var model: ScanModel
    let group: LeftoverGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(group.name).font(.title2.bold())
                Text(group.confidence == .strong
                     ? "These files match an app that is no longer on this Mac."
                     : "Look at these before deciding. Something about the match is uncertain.")
                    .foregroundStyle(.secondary)
                Toggle("Select all", isOn: Binding(
                    get: { group.items.allSatisfy { model.ticked.contains($0.url.path) } },
                    set: { model.setTicked(group.items, $0) }))
                    .padding(.top, 6)
            }
            .padding(16)
            List(group.items) { item in
                ItemRow(item: item, isTicked: Binding(
                    get: { model.ticked.contains(item.url.path) },
                    set: { model.setTicked([item], $0) })) { model.reveal(item) }
            }
            .listStyle(.inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct ItemRow: View {
    let item: LeftoverItem
    @Binding var isTicked: Bool
    let reveal: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle("Select \(item.url.lastPathComponent)", isOn: $isTicked)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.url.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    if item.needsAdmin {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                            .help("macOS will ask for an administrator password to move this")
                            .accessibilityLabel("Needs an administrator password")
                    }
                }
                Text("\(item.location) in \(folder)").font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                if !item.personal.isEmpty { PersonalNote("Contains \(PersonalFiles.describe(item.personal))").font(.callout) }
                Text(item.reason).font(.callout).foregroundStyle(.secondary).lineLimit(2).help(item.reason)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.size.map(sizeText) ?? "Size hidden").monospacedDigit()
                if let date = item.modified {
                    Text(date, format: .dateTime.year().month(.abbreviated).day())
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Button(action: reveal) { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                .accessibilityLabel("Show \(item.url.lastPathComponent) in Finder")
        }
        .padding(.vertical, 6)
    }

    private var folder: String {
        (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

/// The last look before anything moves.
private struct ConfirmView: View {
    @EnvironmentObject private var model: ScanModel
    @Environment(\.dismiss) private var dismiss
    let groups: [LeftoverGroup]

    var body: some View {
        let items = groups.flatMap(\.items)
        let hidden = items.filter { $0.size == nil }.count
        VStack(alignment: .leading, spacing: 12) {
            Text("Clean \(itemCountText(items.count))?").font(.title2.bold())
            Text("Sweep moves these out of your Library and keeps them, so you can undo. Space is freed (\(totalText(items))) only when you delete them from History.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(groups.filter { !$0.personal.isEmpty }) { group in
                PersonalNote("\(group.name) contains \(PersonalFiles.describe(group.personal))")
            }
            if items.contains(where: \.needsAdmin) { PasswordNote() }
            if hidden > 0 {
                PersonalNote("macOS hides what is inside \(itemCountText(hidden)), so Sweep can’t check for saves or documents")
            }
            List {
                ForEach(groups) { group in
                    Section(group.name) {
                        ForEach(group.items) { item in
                            HStack {
                                Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                                    .lineLimit(1).truncationMode(.middle).help(item.url.path)
                                Spacer()
                                if item.confidence == .check { Text("Check this").foregroundStyle(.orange) }
                                Text(item.size.map(sizeText) ?? "Size hidden").foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Clean") { dismiss(); model.cleanTicked() }.buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 620, height: 440)
    }
}

struct PasswordNote: View {
    var body: some View {
        Label("macOS will ask for an administrator password. Sweep never sees it.", systemImage: "lock.fill")
    }
}

/// Points out files that can't be replaced once they are gone.
struct PersonalNote: View {
    private let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

func sizeText(_ bytes: Int64) -> String {
    bytes == 0 ? "Empty" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

private func groupSizeText(_ group: LeftoverGroup) -> String {
    group.size == 0 && group.hasUnknownSize ? "Size hidden" : sizeText(group.size)
}

/// The size of several files, saying so when part of it is hidden.
func totalText(_ items: [LeftoverItem]) -> String {
    let total = items.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
    guard items.contains(where: { $0.size == nil }) else { return sizeText(total) }
    return total == 0 ? "hidden size" : "at least \(sizeText(total))"
}

func itemCountText(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }
