import SwiftUI
import GodoxKit

@MainActor
final class TerminationGuard: NSObject, NSApplicationDelegate {
    weak var protection: TransferWindowGuard?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        protection?.active == true ? .terminateCancel : .terminateNow
    }
}

// Bind to the actual content window, independently of focus or sheet transitions.
// Removing .closable disables performClose (including Command-W) without replacing SwiftUI's delegate.
@MainActor
final class TransferWindowGuard {
    private weak var window: NSWindow?
    private var restoreClose = false
    private(set) var active = false

    func attach(_ window: NSWindow) {
        guard self.window !== window else { return }
        self.window = window
        restoreClose = window.styleMask.contains(.closable)
        if active { window.styleMask.remove(.closable) }
    }

    func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        if value {
            window?.styleMask.remove(.closable)
        } else if restoreClose {
            window?.styleMask.insert(.closable)
        }
    }
}

private struct WindowAnchor: NSViewRepresentable {
    let protection: TransferWindowGuard
    final class Anchor: NSView {
        var protection: TransferWindowGuard?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { protection?.attach(window) }
        }
    }

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        view.protection = protection
        return view
    }
    func updateNSView(_ nsView: Anchor, context: Context) {}
}

@main
struct BoltApp: App {
    @NSApplicationDelegateAdaptor(TerminationGuard.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window(L.t("app.name"), id: "main") {
            ContentView()
                .environmentObject(model)
                .background(WindowAnchor(protection: model.protection))
                .onAppear { delegate.protection = model.protection; model.start() }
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
