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
// The Uninstall page: a grid of apps, then one app with its files, then a confirmation.

import SwiftUI
import SweepCore

/// Shows the grid until an app is chosen.
struct UninstallView: View {
    @EnvironmentObject private var shared: ScanModel
    @EnvironmentObject private var model: UninstallModel
    @State private var search = ""
    @State private var isConfirming = false
    @State private var isHelperOff = false

    /// The apps that match the search field.
    private var apps: [KnownApp] {
        search.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        Group {
            if model.selection == nil { grid } else { details }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if model.selection != nil {
                    Button { model.selection = nil } label: { Label("All Apps", systemImage: "chevron.left") }
                        .help("Back to all apps")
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

    // MARK: App grid

    /// All apps as icons. The grid fits as many columns as the window allows.
    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 118, maximum: 150), spacing: 12)], spacing: 12) {
                ForEach(apps, id: \.path) { app in AppTile(app: app) { model.selection = app.path } }
            }
            .padding(24)
        }
        .searchable(text: $search, prompt: "Find an app")
        .overlay {
            if model.isLoading && model.apps.isEmpty {
                ProgressView("Finding your apps")
            } else if apps.isEmpty {
                Text("No app called “\(search)”").font(.title3).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: One app

    /// The chosen app and its files, or a spinner while the plan is made.
    @ViewBuilder
    private var details: some View {
        if let plan = model.plan {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(plan).padding(.bottom, 8)
                    if let blocker = plan.blocker { blockerCard(blocker) }
                    files(plan)
                }
                .pageWidth()
                .padding(.vertical, 24)
            }
            .safeAreaInset(edge: .bottom) { if plan.blocker == nil { actionBar(plan) } }
        } else {
            ProgressView("Finding its files").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Icon, name and size.
    private func header(_ plan: UninstallPlan) -> some View {
        HStack(spacing: 18) {
            AppIcon(path: plan.app.path, size: 88)
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.app.name).font(.system(.largeTitle, design: .rounded).weight(.semibold)).lineLimit(2)
                Text("\(plan.bundle.size.map(sizeText) ?? "Size hidden") in \((plan.app.path as NSString).deletingLastPathComponent)")
                    .font(.title3).foregroundStyle(.secondary)
            }
        }
    }

    /// Explains why Sweep won't remove this app itself, with a button for its own uninstaller.
    private func blockerCard(_ blocker: UninstallBlocker) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(Color.caution).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(blocker.text).fixedSize(horizontal: false, vertical: true)
                if blocker.uninstaller != nil {
                    Button("Open Its Uninstaller") { isHelperOff = !model.openOwnUninstaller() }.mainButton()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.caution.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// The card with the app's files.
    @ViewBuilder
    private func files(_ plan: UninstallPlan) -> some View {
        if plan.files.isEmpty {
            Text("No other files found").foregroundStyle(.secondary)
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Files only \(plan.app.name) uses").font(.headline)
                    Text(plan.blocker == nil ? "Sweep ticks the ones it is sure about." : "Scan for leftovers after uninstalling to clean what stays.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if plan.blocker == nil {
                    Toggle("Select all", isOn: Binding(
                        get: { plan.files.allSatisfy { model.ticked.contains($0.url.path) } },
                        set: { model.setTicked(plan.files, $0) }))
                }
            }
            LazyVStack(spacing: 0) {
                ForEach(plan.files) { item in
                    if item != plan.files.first { Divider().padding(.leading, 44) }
                    ItemRow(item: item, isTicked: Binding(
                        get: { plan.blocker == nil && model.ticked.contains(item.url.path) },
                        set: { model.setTicked([item], $0) }), canTick: plan.blocker == nil) { shared.reveal(item) }
                }
            }
            .card()
        }
    }

    /// The floating bar with the total and the Uninstall button.
    private func actionBar(_ plan: UninstallPlan) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.tickedFiles.isEmpty ? "The app only" : "The app and \(itemCountText(model.tickedFiles.count))").fontWeight(.medium)
                Text(totalText([plan.bundle] + model.tickedFiles)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            if shared.isWorking { ProgressView().controlSize(.small) }
            Button("Uninstall…") { isConfirming = true }.mainButton()
        }
        .controlSize(.large)
        .disabled(shared.isBusy)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .floatingPanel()
        .padding(16)
    }
}

// MARK: - Grid tile

/// One app in the grid, lighting up under the pointer.
private struct AppTile: View {
    let app: KnownApp
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 8) {
                AppIcon(path: app.path, size: 60)
                Text(app.name)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(.primary.opacity(isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(app.path)
    }
}

// MARK: - Confirmation

/// The last look before an app is removed: every file, and every warning that applies.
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
            HStack(spacing: 12) {
                AppIcon(path: plan.app.path, size: 44)
                Text("Uninstall \(plan.app.name)?").font(.title2.bold())
            }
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
            List([plan.bundle] + files) { ConfirmRow(item: $0) }
            .listStyle(.inset)
            HStack {
                if staying > 0 {
                    Text("\(itemCountText(staying)) not selected will stay").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isOpen ? "Quit and Uninstall" : "Uninstall") { dismiss(); confirm() }.mainButton()
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 620, height: 480)
    }
}
