import SwiftUI

@main
struct SweepApp: App {
    @StateObject private var model: ScanModel
    @StateObject private var uninstall: UninstallModel

    init() {
        let model = ScanModel()
        _model = StateObject(wrappedValue: model)
        _uninstall = StateObject(wrappedValue: UninstallModel(shared: model))
    }

    var body: some Scene {
        Window("Sweep", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(uninstall)
                .frame(minWidth: 780, minHeight: 520)
        }
        .defaultSize(width: 1040, height: 700)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Scan for Leftovers") { model.scan() }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
            }
        }
    }
}
