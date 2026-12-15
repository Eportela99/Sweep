import SwiftUI
import SweepCore

/// Past cleanings, with Undo and permanent delete.
struct HistoryView: View {
    @EnvironmentObject private var model: ScanModel
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: RemovalRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("History").font(.title2.bold())
                Spacer()
                if model.isWorking { ProgressView().controlSize(.small) }
            }
            if model.records.isEmpty {
                Text("Nothing has been cleaned yet")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.records) { record in
                    RecordRow(record: record, undo: { model.undo(record.id) }, delete: { deleting = record })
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
            "Permanently delete \(itemCountText(deleting?.held.count ?? 0))?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { record in
            Button("Delete Permanently", role: .destructive) { model.deletePermanently(record.id) }
            Button("Cancel", role: .cancel) {}
        } message: { record in
            Text("\(record.appNames.joined(separator: ", ")): this can’t be undone.")
        }
        .modifier(NoticeAlert(isActive: true))
    }
}

private struct RecordRow: View {
    let record: RemovalRecord
    let undo: () -> Void
    let delete: () -> Void

    var body: some View {
        DisclosureGroup {
            ForEach(record.entries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text((entry.originalPath as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle).help(entry.originalPath)
                    Text(entry.note ?? label(entry.status)).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.appNames.joined(separator: ", ")).fontWeight(.medium).lineLimit(1)
                    Text("\(record.date.formatted(date: .abbreviated, time: .shortened)), \(summary)")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if !record.held.isEmpty {
                    Button("Undo", action: undo)
                    Button("Delete…", action: delete)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var summary: String {
        if !record.held.isEmpty { return "\(itemCountText(record.held.count)) kept, \(sizeText(record.heldSize))" }
        let restored = record.entries.filter { $0.status == .restored }.count
        let deleted = record.entries.filter { $0.status == .deleted }.count
        return [restored > 0 ? "\(itemCountText(restored)) put back" : nil,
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
