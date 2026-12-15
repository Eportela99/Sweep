import SwiftUI
import SweepCore

struct ContentView: View {
    @EnvironmentObject private var model: ScanModel

    var body: some View {
        Group {
            if let report = model.report {
                ResultsView(report: report)
            } else {
                StartView()
            }
        }
        .toolbar {
            if model.report != nil {
                ToolbarItem(placement: .primaryAction) {
                    if model.isScanning {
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
            Text("Sweep compares the files in your Library folders with the apps on this Mac. This version only looks. It can’t delete anything.")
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

private struct DiskAccessNote: View {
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
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ confidence: Confidence) -> some View {
        let groups = report.groups.filter { $0.confidence == confidence }
        if !groups.isEmpty {
            Section(title) {
                ForEach(groups) { group in
                    HStack {
                        Text(group.name).lineLimit(1)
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
            }
            .padding(16)
            List(group.items) { item in
                ItemRow(item: item) { model.reveal(item) }
            }
            .listStyle(.inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ItemRow: View {
    let item: LeftoverItem
    let reveal: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.url.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    if item.needsAdmin {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                            .help("Removing this would need an administrator password")
                            .accessibilityLabel("Needs an administrator password")
                    }
                }
                Text("\(item.location) in \(folder)").font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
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

private func sizeText(_ bytes: Int64) -> String {
    bytes == 0 ? "Empty" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

private func groupSizeText(_ group: LeftoverGroup) -> String {
    group.size == 0 && group.hasUnknownSize ? "Size hidden" : sizeText(group.size)
}
