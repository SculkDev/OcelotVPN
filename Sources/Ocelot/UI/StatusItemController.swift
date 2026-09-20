import AppKit
import Combine
import OcelotKit
import SwiftUI

/// Owns the menu bar item and the popover hanging off it.
///
/// This replaces SwiftUI's `MenuBarExtra`. Doing it in AppKit means the icon is
/// a template image with guaranteed contrast, the item keeps a stable position
/// across launches via `autosaveName`, and it survives the activation-policy
/// changes the app makes when its window opens and closes.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let model: AppModel
    private var observation: AnyCancellable?
    private var lastIconKey: String = ""

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // Lets macOS remember where the user dragged it.
        statusItem.autosaveName = "OcelotStatusItem"
        statusItem.isVisible = true

        popover.behavior = .transient
        popover.animates = true
        let controller = NSHostingController(
            rootView: MenuPopover().environmentObject(model))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Ocelot"
        }

        updateIcon()


        // Redraw when the connection state changes; `objectWillChange` fires
        // before the value lands, so read it on the next turn of the loop.
        observation = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateIcon() }
        }
    }

    /// Cheap to call often: the image is only redrawn when the state it depicts
    /// actually changes.
    func updateIcon() {
        let awaiting = model.pendingPrompt != nil
        let key = "\(model.stage.rawValue)-\(awaiting)"
        guard key != lastIconKey else { return }
        lastIconKey = key

        statusItem.button?.image = MenuBarIcon.image(stage: model.stage,
                                                     awaitingPrompt: awaiting)
        statusItem.button?.toolTip = awaiting
            ? "Ocelot — waiting for your input"
            : "Ocelot — \(model.stage.label)"
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(sender)
            return
        }
        // An accessory app needs to be activated for the popover to take key
        // focus, otherwise typing a password into it goes nowhere.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        if popover.isShown { popover.performClose(nil) }
    }
}
