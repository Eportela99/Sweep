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
// The History page: past cleanings and uninstalls, with Undo and permanent delete.

import SwiftUI
import SweepCore

// MARK: - Page

/// Past cleanings, with Undo and permanent delete.
struct HistoryView: View {
    @EnvironmentObject private var model: ScanModel
    @State private var deleting: Target?

    /// What a delete would remove: a whole cleaning, or one app's part of it.
    private struct Target {
        let part: RemovalRecord
        let app: String?
    }

    var body: some View {
        Group {
            if model.records.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 46)).foregroundStyle(Color.brand)
                    Text("Nothing here yet").font(.system(.title, design: .rounded).weight(.semibold))
                    Text("Files you clean and apps you uninstall show up here, ready to undo.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        summary.padding(.bottom, 10)
                        ForEach(model.records) { record in
                            RecordCard(record: record, undo: { model.undo(record.id, app: $0) }, delete: { app in
                                deleting = Target(part: app.map { record.only(app: $0) } ?? record, app: app)
                            })
                            .disabled(model.isBusy)
                        }
                    }
                    .pageWidth()
                    .padding(.vertical, 24)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.isBusy { ProgressView().controlSize(.small) }
            }
        }
        .onAppear { model.reloadHistory() }
        // Asks before deleting for good, because that can't be undone.
        .confirmationDialog(
            "Permanently delete \(itemCountText(deleting?.part.held.count ?? 0))?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { target in
            Button("Delete Permanently", role: .destructive) { model.deletePermanently(target.part.id, app: target.app) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            let names = Array(Set(target.part.held.map(\.app))).sorted().joined(separator: ", ")
            let personal = target.part.heldPersonal
            Text(personal.isEmpty ? "\(names): this can’t be undone."
                 : "This includes \(PersonalFiles.describe(personal)).\n\n\(names): this can’t be undone.")
        }
    }

    /// How much space the held files still take up.
    private var summary: some View {
        let held = model.records.reduce(Int64(0)) { $0 + $1.heldSize }
        return VStack(alignment: .leading, spacing: 4) {
            Text(held == 0 ? "Nothing kept" : sizeText(held))
                .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(held == 0 ? "Everything was put back or deleted." : "Kept so you can undo. Delete it to free the space.")
                .font(.title3).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Card for one cleaning

/// Click to open it. When it covers several apps, each one gets its own Undo and Delete.
private struct RecordCard: View {
    let record: RemovalRecord
    /// Both take the app to act on, or nil for the whole cleaning.
    let undo: (String?) -> Void
    let delete: (String?) -> Void
    @State var isOpen = false

    var body: some View {
        let apps = record.appNames
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { withAnimation(.snappyIfPossible) { isOpen.toggle() } } label: {
                    HStack(spacing: 12) {
                        Chevron(isOpen: isOpen)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(apps.joined(separator: ", ")).font(.headline).lineLimit(1).help(apps.joined(separator: ", "))
                            Text("\(record.date.formatted(date: .abbreviated, time: .shortened)), \(summary(record))")
                                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            if !record.heldPersonal.isEmpty {
                                PersonalNote("Contains \(PersonalFiles.describe(record.heldPersonal))").font(.callout)
                            }
                        }
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? "Hides the files" : "Shows the files")
                if !record.held.isEmpty {
                    Button(apps.count > 1 ? "Undo All" : "Undo") { undo(nil) }
                    Button(apps.count > 1 ? "Delete All…" : "Delete…") { delete(nil) }
                }
            }
            .padding(14)
            if isOpen {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(apps.enumerated()), id: \.element) { index, app in
                        let part = record.only(app: app)
                        Divider()
                        if apps.count > 1 {
                            HStack(spacing: 10) {
                                Monogram(name: app, color: .tile(index), size: 24)
                                Text(app).fontWeight(.semibold).lineLimit(1)
                                Text(summary(part)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                if !part.held.isEmpty {
                                    Button("Undo") { undo(app) }.accessibilityLabel("Undo \(app)")
                                    Button("Delete…") { delete(app) }.accessibilityLabel("Delete \(app)")
                                }
                            }
                            .controlSize(.small)
                            .padding(.top, 10)
                            .padding(.horizontal, 14)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(part.entries) { entryRow($0) }
                        }
                        .padding(.leading, 48)
                        .padding(.trailing, 14)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
        .card()
    }

    /// One file and what happened to it.
    private func entryRow(_ entry: RemovedEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text((entry.originalPath as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle).help(entry.originalPath)
            Text(entry.note ?? label(entry.status)).font(.callout).foregroundStyle(.secondary)
            if entry.status == .held, let personal = entry.personal, !personal.isEmpty {
                PersonalNote("Contains \(PersonalFiles.describe(personal))").font(.callout)
            }
        }
    }

    /// Text such as "7 items kept, 688 KB".
    private func summary(_ record: RemovalRecord) -> String {
        let held = record.held.isEmpty ? nil : "\(itemCountText(record.held.count)) kept, \(sizeText(record.heldSize))"
        let restored = record.entries.filter { $0.status == .restored }.count
        let deleted = record.entries.filter { $0.status == .deleted }.count
        return [held, restored > 0 ? "\(itemCountText(restored)) put back" : nil,
                deleted > 0 ? "\(itemCountText(deleted)) deleted" : nil]
            .compactMap { $0 }.joined(separator: ", ").ifEmpty("nothing moved")
    }

    /// The state of a file in words.
    private func label(_ status: RemovedEntry.Status) -> String {
        switch status {
        case .held: return "Kept, can be undone"
        case .restored: return "Put back"
        case .deleted: return "Deleted for good"
        case .failed: return "Not moved"
        }
    }
}

private extension String {
    /// Uses other text when this one is empty.
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
