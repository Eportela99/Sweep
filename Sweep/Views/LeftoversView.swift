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
// The Leftovers page: the start screen, the results, the confirmation and the "left alone" list.
// Views only describe what the screen looks like. They ask ScanModel to do things and never touch files
// themselves.

import SwiftUI
import SweepCore

// MARK: - Page

/// Shows the start screen until there is a result.
struct LeftoversView: View {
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
            ToolbarItem(placement: .primaryAction) {
                if model.report != nil {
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

// MARK: - Start screen

/// Title, short explanation and the Scan button, or progress while scanning.
private struct StartView: View {
    @EnvironmentObject private var model: ScanModel

    var body: some View {
        VStack(spacing: 14) {
            ScanningIcon(isScanning: model.isScanning)
            Text("Find what deleted apps left behind")
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .multilineTextAlignment(.center)
            Text("Sweep compares your Library folders with the apps on this Mac. You choose what to clean, and you can undo it.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Group {
                if model.isScanning {
                    Text(model.step).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 440)
                } else {
                    Button { model.scan() } label: { Text("Scan for Leftovers").padding(.horizontal, 12) }
                        .mainButton()
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .frame(height: 44)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(colors: [.brand.opacity(0.16), .clear], center: UnitPoint(x: 0.5, y: 0.32), startRadius: 0, endRadius: 420)
                .ignoresSafeArea()
        }
    }
}

/// The app icon, with a ring that turns while a scan runs.
private struct ScanningIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isScanning: Bool

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: 124, height: 124)
            .padding(26)
            .overlay {
                if isScanning {
                    TimelineView(.animation(paused: reduceMotion)) { context in
                        let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        Circle()
                            .trim(from: 0, to: 0.3)
                            .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .background(Circle().stroke(.primary.opacity(0.08), lineWidth: 4))
                            .rotationEffect(.degrees(turn * 360))
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(isScanning ? "Scanning" : "Sweep")
    }
}

// MARK: - Results

/// The total, the color bar and a card for each app.
private struct ResultsView: View {
    @EnvironmentObject private var model: ScanModel
    let report: ScanReport
    @State private var isConfirming = false
    @State private var showsLeftAlone = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                summary.padding(.bottom, 10)
                section("Strong match", "These match apps that are no longer on this Mac.", .strong)
                section("Check this", "Something about the match is uncertain, so look before deciding.", .check)
                Button { showsLeftAlone = true } label: {
                    Label("\(itemCountText(report.reviewableSkips.count)) left alone", systemImage: "hand.raised")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.brand)
                .padding(.top, 8)
                .help("See what Sweep kept, and why")
            }
            .pageWidth()
            .padding(.vertical, 24)
        }
        .safeAreaInset(edge: .bottom) {
            if !model.ticked.isEmpty { actionBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.snappyIfPossible, value: model.ticked.isEmpty)
        .sheet(isPresented: $isConfirming) { ConfirmView(groups: model.tickedGroups) }
        .sheet(isPresented: $showsLeftAlone) { LeftAloneView(entries: report.reviewableSkips) }
    }

    /// Big total at the top, or a friendly message when there is nothing to clean.
    @ViewBuilder
    private var summary: some View {
        if report.groups.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Color.brand)
                Text("No leftovers found").font(.system(.title, design: .rounded).weight(.semibold))
                Text("Everything in your Library belongs to an app on this Mac.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(sizeText(report.totalSize)).font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                Text("\(itemCountText(report.itemCount)) from \(report.groups.count == 1 ? "1 app" : "\(report.groups.count) apps"). Tick what you want to clean.")
                    .font(.title3).foregroundStyle(.secondary)
                SizeBar(parts: report.groups.enumerated().map { (size: $1.size, color: .tile($0)) })
            }
        }
    }

    /// One heading with the cards below it. Left out when it has no apps.
    @ViewBuilder
    private func section(_ title: String, _ text: String, _ confidence: Confidence) -> some View {
        let groups = Array(report.groups.enumerated()).filter { $0.element.confidence == confidence }
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
            .padding(.top, 10)
            ForEach(groups, id: \.element.id) { index, group in GroupCard(group: group, color: .tile(index)) }
        }
    }

    /// The floating bar with the Clean button. It appears once something is ticked.
    private var actionBar: some View {
        let items = model.tickedGroups.flatMap(\.items)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(itemCountText(items.count)) selected").fontWeight(.medium)
                Text(totalText(items)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button("Clear") { model.setTicked(items, false) }
            Button("Clean…") { isConfirming = true }.mainButton()
        }
        .controlSize(.large)
        .disabled(model.isBusy)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .floatingPanel()
        .padding(16)
    }
}

/// How the space is split between apps.
private struct SizeBar: View {
    let parts: [(size: Int64, color: Color)]

    var body: some View {
        let shown = parts.filter { $0.size > 0 }
        let total = max(shown.reduce(0) { $0 + Double($1.size) }, 1)
        GeometryReader { space in
            // Every app stays visible, so the small ones get a little more than their share.
            let spare = max(space.size.width - CGFloat(shown.count) * 8, 0)
            HStack(spacing: 2) {
                ForEach(shown.indices, id: \.self) { index in
                    shown[index].color.frame(width: 6 + spare * Double(shown[index].size) / total)
                }
            }
        }
        .frame(height: 12)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

// MARK: - Cards and rows

/// One app's leftovers. Click to open it and see the files.
private struct GroupCard: View {
    @EnvironmentObject private var model: ScanModel
    let group: LeftoverGroup
    let color: Color
    @State private var isOpen = false

    var body: some View {
        let ticked = group.items.filter { model.ticked.contains($0.url.path) }.count
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle("Select all files of \(group.name)", isOn: Binding(
                    get: { ticked == group.items.count },
                    set: { model.setTicked(group.items, $0) }))
                    .labelsHidden()
                Button { withAnimation(.snappyIfPossible) { isOpen.toggle() } } label: {
                    HStack(spacing: 12) {
                        Monogram(name: group.name, color: color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name).font(.headline).lineLimit(1)
                            Text(ticked > 0 && ticked < group.items.count ? "\(ticked) of \(itemCountText(group.items.count)) selected" : itemCountText(group.items.count))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if !group.personal.isEmpty { Pill(text: "Contains \(PersonalFiles.describe(group.personal))", color: .caution) }
                        Text(group.size == 0 && group.hasUnknownSize ? "Size hidden" : sizeText(group.size))
                            .font(.title3.weight(.medium)).monospacedDigit()
                        Chevron(isOpen: isOpen)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? "Hides the files" : "Shows the files")
            }
            .padding(14)
            if isOpen {
                ForEach(group.items) { item in
                    Divider().padding(.leading, 44)
                    ItemRow(item: item, isTicked: Binding(
                        get: { model.ticked.contains(item.url.path) },
                        set: { model.setTicked([item], $0) })) { model.reveal(item) }
                }
            }
        }
        .card()
    }
}

/// One file: checkbox, name, folder, reason, size and a Finder button. Also used on the Uninstall page.
struct ItemRow: View {
    let item: LeftoverItem
    // @Binding is a two-way link to a value stored elsewhere, here the ticked files in the model.
    @Binding var isTicked: Bool
    var canTick = true
    let reveal: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle("Select \(item.url.lastPathComponent)", isOn: $isTicked).labelsHidden().disabled(!canTick)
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
            Button(action: reveal) { Image(systemName: "folder") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                .accessibilityLabel("Show \(item.url.lastPathComponent) in Finder")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var folder: String {
        (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

// MARK: - Sheets

/// Lists what Sweep decided to keep, and why.
private struct LeftAloneView: View {
    @Environment(\.dismiss) private var dismiss
    let entries: [SkippedEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Left alone").font(.title2.bold())
                Text("Sweep thinks something on this Mac still uses these. Files that belong to macOS are not shown.")
                    .foregroundStyle(.secondary)
            }
            List(entries, id: \.self) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text((entry.path as NSString).lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text("\(entry.reason), in \(((entry.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640, height: 480)
    }
}

/// The last look before anything moves.
struct ConfirmView: View {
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
                    Section(group.name) { ForEach(group.items) { ConfirmRow(item: $0) } }
                }
            }
            .listStyle(.inset)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Clean") { dismiss(); model.cleanTicked() }.mainButton()
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 620, height: 460)
    }
}

/// One file in a confirmation list.
struct ConfirmRow: View {
    let item: LeftoverItem

    var body: some View {
        HStack {
            Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle).help(item.url.path)
            Spacer()
            if item.confidence == .check { Pill(text: "Check this", color: .caution) }
            Text(item.size.map(sizeText) ?? "Size hidden").foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

// MARK: - Animation

extension Animation {
    /// The system's short spring where there is one.
    static var snappyIfPossible: Animation {
        if #available(macOS 14, *) { return .snappy(duration: 0.25) }
        return .easeOut(duration: 0.2)
    }
}
