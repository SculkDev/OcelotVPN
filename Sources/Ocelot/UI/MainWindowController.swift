import AppKit
import SwiftUI

/// Hosts ``MainWindowView`` in a window the app controls directly.
///
/// SwiftUI's `Window` scene can only be opened through `openWindow`, which is
/// unavailable from AppKit — and this app's window is opened from the menu bar
/// item, from a reopen event, and when the server asks a question. Owning the
/// window outright makes all three paths the same code.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClose: () -> Void

    init(model: AppModel, onClose: @escaping () -> Void) {
        self.onClose = onClose

        let hosting = NSHostingController(rootView: MainWindowView()
            .environmentObject(model))
        window = NSWindow(contentViewController: hosting)
        window.title = "Ocelot"
        window.setContentSize(NSSize(width: 860, height: 660))
        window.contentMinSize = NSSize(width: 700, height: 540)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("OcelotMainWindow")
        super.init()
        window.delegate = self
    }

    var isVisible: Bool { window.isVisible }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing returns Ocelot to the menu bar; it never quits the app.
    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
