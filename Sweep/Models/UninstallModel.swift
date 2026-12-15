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
// The memory of the Uninstall page: the list of apps, the chosen app and the plan for removing it.
// It borrows ScanModel for messages, history and the busy state.

import AppKit
import SweepCore

/// Picks an installed app, lists its files and uninstalls it.
@MainActor
final class UninstallModel: ObservableObject {
    // MARK: What the page shows

    @Published private(set) var apps: [KnownApp] = []
    @Published private(set) var isLoading = false
    @Published private(set) var plan: UninstallPlan?
    @Published private(set) var ticked: Set<String> = []
    /// Path of the chosen app. Changing it makes a new plan right away.
    @Published var selection: String? { didSet { if selection != oldValue { makePlan() } } }

    /// Everything known about the apps on this Mac, kept so each plan doesn't have to look again.
    private var inventory: Inventory?
    /// Busy state, messages and history are shared with the rest of the app.
    private let shared: ScanModel

    init(shared: ScanModel) { self.shared = shared }

    /// The chosen files, for the confirmation list.
    var tickedFiles: [LeftoverItem] { (plan?.files ?? []).filter { ticked.contains($0.url.path) } }
    /// Whether the chosen app is running now.
    var isOpen: Bool { plan.map { !Uninstaller.running($0.app).isEmpty } ?? false }

    // MARK: Apps and plans

    /// Finds the installed apps. Also called after an uninstall or Undo, because the list has changed.
    func load() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            let (inventory, apps) = await Task.detached(priority: .userInitiated) {
                let inventory = InventoryBuilder.build()
                return (inventory, Uninstaller.choices(in: inventory))
            }.value
            self.inventory = inventory
            self.apps = apps
            isLoading = false
            if let selection, !apps.contains(where: { $0.path == selection }) { self.selection = nil } else { makePlan() }
        }
    }

    /// Works out which files belong to the chosen app, then ticks the sure ones.
    private func makePlan() {
        plan = nil
        ticked = []
        guard let inventory, let app = apps.first(where: { $0.path == selection }) else { return }
        Task {
            let plan = await Task.detached(priority: .userInitiated) { Uninstaller().plan(for: app, inventory: inventory) }.value
            // The person may have picked another app in the meantime.
            guard selection == app.path else { return }
            self.plan = plan
            ticked = plan.suggested
        }
    }

    /// Ticks or unticks files.
    func setTicked(_ items: [LeftoverItem], _ on: Bool) {
        let paths = items.map(\.url.path)
        if on { ticked.formUnion(paths) } else { ticked.subtract(paths) }
    }

    // MARK: The developer's own uninstaller

    /// Opens the developer's own uninstaller. Returns false, without opening it, when its helper is off.
    func openOwnUninstaller() -> Bool {
        guard let blocker = plan?.blocker, let own = blocker.uninstaller else { return true }
        if blocker.isHelperOff { return false }
        NSWorkspace.shared.open(own)
        return true
    }

    /// Opens it even though its helper is off, because the person said so.
    func openAnyway() {
        if let own = plan?.blocker?.uninstaller { NSWorkspace.shared.open(own) }
    }

    /// Opens Login Items & Extensions, where background helpers are switched on.
    func openBackgroundItemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Uninstalling

    /// Removes the app and the ticked files. Called only after the person confirmed.
    func uninstall() {
        guard let app = plan?.app, !shared.isBusy else { return }
        let files = ticked
        shared.isWorking = true
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await Uninstaller().uninstall(app, files: files)
                }.value
                shared.isWorking = false
                shared.finishUninstall(of: app, result)
            } catch {
                shared.isWorking = false
                shared.notice = .init(title: "\(app.name) was not uninstalled", text: error.localizedDescription)
            }
            load()
        }
    }
}
