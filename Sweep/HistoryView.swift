import SwiftUI
import SweepCore

/// Past cleanings, with Undo and permanent delete.
struct HistoryView: View {
    @EnvironmentObject private var model: ScanModel
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: Target?

    /// What a delete would remove: a whole cleaning, or one app's part of it.
    private struct Target {
        let part: RemovalRecord
        let app: String?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("History").font(.title2.bold())
                Spacer()
                if model.isWorking { ProgressView().controlSize(.small) }
            }
            if model.records.isEmpty {
                Text("Nothing has been cleaned or uninstalled yet")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.records) { record in
                    RecordRow(record: record, undo: { model.undo(record.id, app: $0) }, delete: { app in
                        deleting = Target(part: app.map { record.only(app: $0) } ?? record, app: app)
                    })
                        .disabled(model.isBusy)
                }
                .listStyle(.inset)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 660, height: 460)
        .onAppear { model.reloadHistory() }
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
        .modifier(NoticeAlert(isActive: true))
    }
}

private struct RecordRow: View {
    let record: RemovalRecord
    /// Both take the app to act on, or nil for the whole cleaning.
    let undo: (String?) -> Void
    let delete: (String?) -> Void

    var body: some View {
        let apps = record.appNames
        DisclosureGroup {
            ForEach(apps, id: \.self) { app in
                let part = record.only(app: app)
                if apps.count > 1 {
                    HStack {
                        Text(app).fontWeight(.medium).lineLimit(1)
                        Text(summary(part)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        if !part.held.isEmpty {
                            Button("Undo") { undo(app) }.accessibilityLabel("Undo \(app)")
                            Button("Delete…") { delete(app) }.accessibilityLabel("Delete \(app)")
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 8)
                }
                ForEach(part.entries) { entryRow($0) }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(apps.joined(separator: ", ")).fontWeight(.medium).lineLimit(1).help(apps.joined(separator: ", "))
                    Text("\(record.date.formatted(date: .abbreviated, time: .shortened)), \(summary(record))")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    if !record.heldPersonal.isEmpty {
                        PersonalNote("Contains \(PersonalFiles.describe(record.heldPersonal))").font(.callout)
                    }
                }
                Spacer()
                if !record.held.isEmpty {
                    Button(apps.count > 1 ? "Undo All" : "Undo") { undo(nil) }
                    Button(apps.count > 1 ? "Delete All…" : "Delete…") { delete(nil) }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func entryRow(_ entry: RemovedEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text((entry.originalPath as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle).help(entry.originalPath)
            Text(entry.note ?? label(entry.status)).font(.callout).foregroundStyle(.secondary)
            if entry.status == .held, let personal = entry.personal, !personal.isEmpty {
                PersonalNote("Contains \(PersonalFiles.describe(personal))").font(.callout)
            }
        }
        .padding(.vertical, 2)
    }

    private func summary(_ record: RemovalRecord) -> String {
        let held = record.held.isEmpty ? nil : "\(itemCountText(record.held.count)) kept, \(sizeText(record.heldSize))"
        let restored = record.entries.filter { $0.status == .restored }.count
        let deleted = record.entries.filter { $0.status == .deleted }.count
        return [held, restored > 0 ? "\(itemCountText(restored)) put back" : nil,
                deleted > 0 ? "\(itemCountText(deleted)) deleted" : nil]
            .compactMap { $0 }.joined(separator: ", ").ifEmpty("nothing moved")
    }

    private func label(_ status: RemovedEntry.Status) -> String {
        switch status {
        case .held: return "Kept, can be undone"
        case .restored: return "Put back"
        case .deleted: return "Deleted for good"
        case .failed: return "Not moved"
        }
    }
}

/// Shows the model's messages. Only the front-most view should have it active.
struct NoticeAlert: ViewModifier {
    @EnvironmentObject private var model: ScanModel
    let isActive: Bool

    func body(content: Content) -> some View {
        content.alert(
            model.notice?.title ?? "",
            isPresented: Binding(get: { isActive && model.notice != nil }, set: { if !$0 { model.notice = nil } }),
            presenting: model.notice
        ) { notice in
            Button("OK") {}
            if let id = notice.undo { Button("Undo") { model.undo(id) } }
        } message: { Text($0.text) }
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
