import SwiftUI
import GodoxKit

@MainActor
final class TerminationGuard: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.updating == true ? .terminateCancel : .terminateNow
    }
}

@main
struct BoltApp: App {
    @NSApplicationDelegateAdaptor(TerminationGuard.self) private var delegate
    @State private var guardedWindow: NSWindow?
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window(L.t("app.name"), id: "main") {
            ContentView()
                .environmentObject(model)
                .onAppear { delegate.model = model; model.start() }
                .onChange(of: model.updating) { active in
                    if active {
                        guardedWindow = NSApp.mainWindow?.sheetParent ?? NSApp.mainWindow
                        guardedWindow?.styleMask.remove(.closable)
                    } else {
                        guardedWindow?.styleMask.insert(.closable)
                        guardedWindow = nil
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
