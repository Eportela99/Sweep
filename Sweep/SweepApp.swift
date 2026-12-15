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
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 980, height: 640)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Scan for Leftovers") { model.scan() }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
            }
        }
    }
}
