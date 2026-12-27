import SwiftUI
import GodoxKit

@main
struct BoltApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window(L.t("app.name"), id: "main") {
            ContentView()
                .environmentObject(model)
                .onAppear { model.start() }
                .onChange(of: model.updating) { active in
                    for window in NSApp.windows {
                        window.standardWindowButton(.closeButton)?.isEnabled = !active
                    }
                }
                .onDisappear { model.stop() }
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit Bolt") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .disabled(model.updating)
            }
        }
    }
}
