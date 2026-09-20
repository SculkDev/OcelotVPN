import AppKit
import OcelotKit
import SwiftUI

/// Ocelot is a menu bar app. The status item, the popover and the window are
/// all created by ``AppDelegate`` in AppKit — SwiftUI supplies the views but
/// not the plumbing, because `MenuBarExtra` drew an icon whose colours came
/// from the app's appearance rather than the menu bar's, and `Window` scenes
/// cannot be opened from AppKit at all.
///
/// The `Settings` scene exists only because `App` requires one; it is never
/// shown. Menu commands hang off it so their shortcuts still work.
@main
struct OcelotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            // There is no settings UI in that scene — Ocelot's settings live in
            // the main window — so the menu item must not offer to open it.
            CommandGroup(replacing: .appSettings) { }
            CommandGroup(replacing: .newItem) {
                Button("New Profile") {
                    _ = model.addProfile()
                    model.requestedTab = .connection
                    AppDelegate.shared?.showMainWindow()
                }
                .keyboardShortcut("n")
            }
            CommandGroup(after: .newItem) {
                Button("Ocelot Window") { AppDelegate.shared?.showMainWindow() }
                    .keyboardShortcut("0")
            }
            CommandMenu("Connection") {
                Button(model.isConnected ? "Disconnect" : "Connect") {
                    model.toggleConnection()
                }
                .keyboardShortcut("k")

                Divider()

                Button("Show Activity Log") {
                    model.requestedTab = .log
                    AppDelegate.shared?.showMainWindow()
                }
                .keyboardShortcut("l")

                Button("Re-check Helper") { model.refreshHelperStatus() }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var shared: AppDelegate?

    private var statusItem: StatusItemController?
    private var mainWindow: MainWindowController?
    private let model = AppModel.shared

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyActivationPolicy()

        // Design-review modes; see DesignGallery.
        if let directory = DesignGallery.requestedDirectory {
            DesignGallery.renderAndExit(to: directory)
            return
        }
        if let directory = WindowCapture.requestedDirectory {
            WindowCapture.run(directory: directory, model: model) { [weak self] in
                self?.showMainWindow()
            }
            return
        }

        statusItem = StatusItemController(model: model)
        dismissPlaceholderScene()

        // A question from the server needs a real window: the popover closes on
        // the first click elsewhere, taking the half-typed answer with it.
        NotificationCenter.default.addObserver(
            forName: AppModel.needsAttention, object: nil, queue: .main
        ) { [weak self] _ in
            self?.showMainWindow()
        }

        // Nothing is configured yet, so the menu bar has nothing useful to
        // offer: open the window and explain.
        if model.profiles.isEmpty {
            showMainWindow()
        }

        autoConnectIfRequested()
    }

    /// `App` demands at least one scene, and SwiftUI presents the only one it
    /// has — an empty `Settings` window. Ocelot's windows are all AppKit, so
    /// close the placeholder before anyone sees it.
    private func dismissPlaceholderScene() {
        // SwiftUI creates it slightly after launch, and re-creates it if the
        // app is activated early, so sweep twice.
        for delay in [0.05, 0.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                for window in NSApp.windows where window.isVisible {
                    // Only SwiftUI scene windows: Ocelot's own window is a plain
                    // NSWindow, and the status item and popover are neither.
                    guard String(describing: type(of: window)).contains("AppKitWindow")
                    else { continue }
                    window.close()
                }
            }
        }
    }

    func showMainWindow() {
        if mainWindow == nil {
            mainWindow = MainWindowController(model: model) { [weak self] in
                self?.windowIsOpen = false
            }
        }
        windowIsOpen = true
        mainWindow?.show()
        model.refreshHelperStatus()
    }

    /// Clicking the Dock icon, or launching again, brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return true
    }

    /// Closing the window must not quit a menu bar app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Quitting with a tunnel up used to leave the session open on the server,
    /// because nothing told openconnect to log out.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.stage != .idle else { return .terminateNow }

        model.disconnect()
        var observer: NSObjectProtocol?
        observer = NotificationCenter.default.addObserver(
            forName: AppModel.didReachIdle, object: nil, queue: .main
        ) { _ in
            if let observer { NotificationCenter.default.removeObserver(observer) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        // Do not hang on a server that will not answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    // MARK: - Dock presence

    var windowIsOpen = false {
        didSet { applyActivationPolicy() }
    }

    /// Ocelot lives in the menu bar and only takes a Dock icon while its window
    /// is open, unless the user asked for one permanently.
    private func applyActivationPolicy() {
        let wantsDock = UserDefaults.standard.bool(forKey: "showInDock") || windowIsOpen
        NSApp.setActivationPolicy(wantsDock ? .regular : .accessory)
    }

    /// Dials the profile named in preferences, once, shortly after launch.
    private func autoConnectIfRequested() {
        guard let id = model.preferences.autoConnectProfileID,
              let uuid = UUID(uuidString: id),
              let profile = model.profiles.first(where: { $0.id == uuid }),
              model.stage == .idle else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, model.stage == .idle else { return }
            model.connect(profile)
        }
    }
}
