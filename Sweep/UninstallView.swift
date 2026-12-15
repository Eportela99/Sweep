import SwiftUI
import SweepCore

struct UninstallView: View {
    @EnvironmentObject private var shared: ScanModel
    @EnvironmentObject private var model: UninstallModel
    @State private var search = ""
    @State private var isConfirming = false
    @State private var isHelperOff = false

    private var apps: [KnownApp] {
        search.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationSplitView {
            List(apps, id: \.path, selection: $model.selection) { app in
                HStack(spacing: 8) {
                    AppIcon(path: app.path, size: 22)
                    Text(app.name).lineLimit(1)
                }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "Find an app")
            .navigationSplitViewColumnWidth(min: 230, ideal: 270)
            .overlay { if model.isLoading && model.apps.isEmpty { ProgressView() } }
        } detail: {
            VStack(spacing: 0) {
                if !shared.hasDiskAccess { DiskAccessNote().padding([.horizontal, .top], 16) }
                if let plan = model.plan {
                    planView(plan)
                } else if model.selection != nil {
                    ProgressView("Finding its files").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("Select an app to see everything it uses")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { model.load() }
        // Undo in History can bring an app back.
        .onChange(of: shared.records) { _ in model.load() }
        .alert("\(model.plan?.app.name ?? "This app") needs to be switched on first", isPresented: $isHelperOff) {
            Button("Open Settings") { model.openBackgroundItemSettings() }
            Button("Open Uninstaller Anyway") { model.openAnyway() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
            Its uninstaller needs a background helper that isn’t running, so it would probably stop with an error.

            1. In Login Items & Extensions, turn on the background items from this developer.
            2. Come back and press Open Its Uninstaller again.

            If they are already on, restart your Mac and try again. If that doesn’t help, install the app again over this one.
            """)
        }
        .sheet(isPresented: $isConfirming) {
            if let plan = model.plan {
                ConfirmUninstallView(plan: plan, files: model.tickedFiles, isOpen: model.isOpen) { model.uninstall() }
            }
        }
    }

    @ViewBuilder
    private func planView(_ plan: UninstallPlan) -> some View {
        HStack(spacing: 12) {
            AppIcon(path: plan.app.path, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(plan.app.name).font(.title2.bold())
                Text("\(plan.bundle.size.map(sizeText) ?? "Size hidden") in \((plan.app.path as NSString).deletingLastPathComponent)")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !plan.files.isEmpty {
                Toggle("Select all files", isOn: Binding(
                    get: { plan.files.allSatisfy { model.ticked.contains($0.url.path) } },
                    set: { model.setTicked(plan.files, $0) }))
            }
        }
        .padding(16)
        if plan.files.isEmpty {
            Text("No other files found")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(plan.files) { item in
                ItemRow(item: item, isTicked: Binding(
                    get: { model.ticked.contains(item.url.path) },
                    set: { model.setTicked([item], $0) })) { shared.reveal(item) }
            }
            .listStyle(.inset)
        }
        Divider()
        HStack {
            if let blocker = plan.blocker {
                Label(blocker.text, systemImage: "hand.raised.fill")
                    .lineLimit(4)
                    .frame(minWidth: 200, alignment: .leading)
            } else {
                Text("\(model.tickedFiles.isEmpty ? "The app only" : "The app and \(itemCountText(model.tickedFiles.count))"), \(totalText([plan.bundle] + model.tickedFiles))")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if shared.isWorking { ProgressView().controlSize(.small) }
            if plan.blocker?.uninstaller != nil {
                Button("Open Its Uninstaller") { isHelperOff = !model.openOwnUninstaller() }
            } else {
                Button("Uninstall…") { isConfirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(plan.blocker != nil)
            }
        }
        .disabled(shared.isBusy)
        .padding(12)
    }
}

struct ConfirmUninstallView: View {
    @Environment(\.dismiss) private var dismiss
    let plan: UninstallPlan
    let files: [LeftoverItem]
    let isOpen: Bool
    let confirm: () -> Void

    var body: some View {
        let personal = files.reduce(into: Set<PersonalFiles>()) { $0.formUnion($1.personal) }
        let hidden = files.filter { $0.size == nil }.count
        let staying = plan.files.count - files.count
        VStack(alignment: .leading, spacing: 12) {
            Text("Uninstall \(plan.app.name)?").font(.title2.bold())
            Text("Sweep moves the app and these files out of the way and keeps them, so you can undo. Space is freed (\(totalText([plan.bundle] + files))) only when you delete them from History.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if isOpen { Label("\(plan.app.name) is open. Sweep will ask it to quit first.", systemImage: "info.circle") }
            if ([plan.bundle] + files).contains(where: \.needsAdmin) { PasswordNote() }
            if !plan.drivers.isEmpty {
                Label("Sweep leaves its driver in place: \(plan.drivers.joined(separator: ", "))", systemImage: "info.circle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !personal.isEmpty { PersonalNote("These files contain \(PersonalFiles.describe(personal))") }
            if hidden > 0 {
                PersonalNote("macOS hides what is inside \(itemCountText(hidden)), so Sweep can’t check for saves or documents")
            }
            List([plan.bundle] + files) { item in
                HStack {
                    Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle).help(item.url.path)
                    Spacer()
                    if item.confidence == .check { Text("Check this").foregroundStyle(.orange) }
                    Text(item.size.map(sizeText) ?? "Size hidden").foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .listStyle(.inset)
            HStack {
                if staying > 0 {
                    Text("\(itemCountText(staying)) not selected will stay").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isOpen ? "Quit and Uninstall" : "Uninstall") { dismiss(); confirm() }.buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 620, height: 440)
    }
}

private struct AppIcon: View {
    let path: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
