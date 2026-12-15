import SwiftUI

@main
struct SweepApp: App {
    @StateObject private var model = ScanModel()

    var body: some Scene {
        Window("Sweep", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 980, height: 640)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Scan for Leftovers") { model.scan() }
                    .keyboardShortcut("r")
                    .disabled(model.isScanning)
            }
        }
    }
}
