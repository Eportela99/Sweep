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
// The front door of the app. macOS starts here: this file creates the shared data, opens the window and adds the
// menu command.
// Nothing about scanning or cleaning happens here.

import SwiftUI

// Marks the type that macOS launches. An app has exactly one.
@main
struct SweepApp: App {
    // MARK: Shared data

    // @StateObject keeps each model alive for as long as the app runs.
    @StateObject private var model: ScanModel
    @StateObject private var uninstall: UninstallModel

    // Both models are made here because the uninstall model needs the scan model, for the shared history and
    // messages.
    init() {
        let model = ScanModel()
        _model = StateObject(wrappedValue: model)
        _uninstall = StateObject(wrappedValue: UninstallModel(shared: model))
    }

    // MARK: Window and menu

    var body: some Scene {
        Window("Sweep", id: "main") {
            ContentView()
                // Hands the models to every view inside, so they don't have to be passed along one by one.
                .environmentObject(model)
                .environmentObject(uninstall)
                .frame(minWidth: 780, minHeight: 520)
        }
        .defaultSize(width: 1040, height: 700)
        .commands {
            // Adds "Scan for Leftovers" (Cmd+R) to the File menu.
            CommandGroup(after: .newItem) {
                Button("Scan for Leftovers") { model.scan() }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
            }
        }
    }
}
