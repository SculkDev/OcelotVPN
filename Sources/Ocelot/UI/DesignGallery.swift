import OcelotKit
import SwiftUI

/// Design-review harness. Set `OCELOT_RENDER_DIR=/some/dir` and launch Ocelot:
/// it renders the mascot and popover in every connection state to PNGs and
/// exits, which is how the visuals get checked without clicking through the app.
enum DesignGallery {
    static var requestedDirectory: String? {
        ProcessInfo.processInfo.environment["OCELOT_RENDER_DIR"]
    }

    @MainActor
    static func renderAndExit(to directory: String) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)

        renderMenuBarIcons(to: directory)

        for (name, view) in scenes() {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                FileHandle.standardError.write(Data("could not render \(name)\n".utf8))
                continue
            }
            try? png.write(to: URL(fileURLWithPath: "\(directory)/\(name).png"))
        }
        exit(0)
    }

    /// The status bar icon is a template image drawn with Core Graphics, so it
    /// cannot be checked through `ImageRenderer` like the SwiftUI views. Draw it
    /// over both menu bar backgrounds instead — an icon that vanishes against
    /// one of them is exactly the bug this exists to catch.
    @MainActor
    private static func renderMenuBarIcons(to directory: String) {
        let states: [(String, VPNStage, Bool)] = [
            ("idle", .idle, false), ("connecting", .negotiating, false),
            ("connected", .connected, false), ("failed", .failed, false),
            ("prompt", .authenticating, true),
        ]
        let scale: CGFloat = 4
        let cell = CGSize(width: 34, height: 26)
        let size = NSSize(width: cell.width * CGFloat(states.count), height: cell.height * 2)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, background) in [NSColor.white, NSColor.black].enumerated() {
            background.setFill()
            NSBezierPath(rect: CGRect(x: 0, y: CGFloat(row) * cell.height,
                                      width: size.width, height: cell.height)).fill()
            for (column, state) in states.enumerated() {
                let icon = MenuBarIcon.image(stage: state.1, awaitingPrompt: state.2)
                // Template images carry no colour; the menu bar tints them by
                // contrast, so mimic that here.
                let tinted = NSImage(size: icon.size, flipped: false) { rect in
                    icon.draw(in: rect)
                    (row == 0 ? NSColor.black : NSColor.white).set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: CGRect(x: CGFloat(column) * cell.width + 8,
                                       y: CGFloat(row) * cell.height + 4,
                                       width: 18, height: 18))
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(directory)/menubar-icons.png"))
        }
    }

    @MainActor
    private static func scenes() -> [(String, AnyView)] {
        var scenes: [(String, AnyView)] = []

        let moods: [(String, Mascot.Mood)] = [
            ("idle", .sleepy), ("connecting", .curious),
            ("connected", .happy), ("failed", .worried), ("prompt", .waving),
        ]
        scenes.append(("mascots", AnyView(
            HStack(spacing: 18) {
                ForEach(moods, id: \.0) { name, mood in
                    VStack(spacing: 6) {
                        Mascot(mood: mood, size: 96)
                        Text(name).font(.ocelotCaption).foregroundStyle(Palette.inkSoft)
                    }
                }
            }
            .padding(20)
            .background(Palette.surface)
        )))

        for (name, model) in [("popover-idle", MockModels.idle()),
                              ("popover-connected", MockModels.connected()),
                              ("popover-failed", MockModels.failed())] {
            scenes.append((name, AnyView(
                MenuPopover().environmentObject(model)
            )))
        }

        for (name, tab, model) in [
            ("window-connected", MainTab.connection, MockModels.connected()),
            ("window-idle", MainTab.connection, MockModels.idle()),
            ("window-log", MainTab.log, MockModels.logged()),
            ("window-settings", MainTab.settings, MockModels.idle()),
        ] {
            model.requestedTab = tab
            scenes.append((name, AnyView(
                MainWindowView()
                    .environmentObject(model)
                    .frame(width: 880, height: 660)
            )))
        }

        scenes.append(("prompt-token", AnyView(
            PromptSheet(prompt: PromptRequest(id: "1",
                                              label: "Enter your 6-digit passcode:",
                                              kind: .secret,
                                              context: [
                                                "Login failed: the code you entered has expired.",
                                                "Open your authenticator and try the current code.",
                                              ]),
                        onSubmit: { _ in }, onTrust: { _ in }, onCancel: {})
        )))

        scenes.append(("prompt-cert", AnyView(
            PromptSheet(prompt: PromptRequest(
                            id: "2",
                            label: "Enter 'yes' to accept, 'no' to abort; anything else to view:",
                            kind: .certTrust,
                            certPin: "pin-sha256:8dK2mGz1qP0rW5tYvB7nXcQeR4sLu9AhJfN3oVzT6Ik="),
                        onSubmit: { _ in }, onTrust: { _ in }, onCancel: {})
        )))

        return scenes
    }
}

/// Sample data for the gallery. Never used by the shipping UI.
@MainActor
private enum MockModels {
    static func base() -> AppModel {
        let model = AppModel()
        model.profiles = [
            Profile(name: "Work VPN", server: "vpn.corp.example.com",
                    proto: .anyconnect, username: "eduard", emoji: "🏢"),
            Profile(name: "Lab", server: "lab.example.net",
                    proto: .fortinet, username: "root", emoji: "🔬"),
        ]
        model.selectedProfileID = model.profiles.first?.id
        return model
    }

    static func idle() -> AppModel { base() }

    static func connected() -> AppModel {
        let model = base()
        model.previewConnected(profileID: model.profiles[0].id)
        return model
    }

    static func logged() -> AppModel {
        let model = connected()
        model.previewLogs()
        return model
    }

    static func failed() -> AppModel {
        let model = base()
        model.previewFailed(message: "Login failed. The server rejected those credentials.")
        return model
    }
}

/// Screenshots of the live window, taken by the app itself.
///
/// `ImageRenderer` cannot lay out `ScrollView` content and draws AppKit
/// controls poorly, so the window is captured from the real view hierarchy
/// instead. Set `OCELOT_CAPTURE_DIR=/some/dir`.
enum WindowCapture {
    static var requestedDirectory: String? {
        ProcessInfo.processInfo.environment["OCELOT_CAPTURE_DIR"]
    }

    @MainActor
    static func run(directory: String, model: AppModel, open: @escaping () -> Void) {
        try? FileManager.default.createDirectory(atPath: directory,
                                                withIntermediateDirectories: true)
        model.installGalleryFixtures()
        open()

        var steps: [(String, () -> Void)] = [
            ("window-connected", {
                model.requestedTab = .connection
                model.previewConnected(profileID: model.profiles[0].id)
            }),
            ("window-connected-narrow", {
                NSApp.windows.first(where: { $0.title == "Ocelot" })?
                    .setContentSize(NSSize(width: 700, height: 660))
            }),
            ("window-connected-medium", {
                NSApp.windows.first(where: { $0.title == "Ocelot" })?
                    .setContentSize(NSSize(width: 780, height: 660))
            }),
            ("window-connected-wide", {
                NSApp.windows.first(where: { $0.title == "Ocelot" })?
                    .setContentSize(NSSize(width: 1000, height: 660))
            }),
            ("window-log", {
                NSApp.windows.first(where: { $0.title == "Ocelot" })?
                    .setContentSize(NSSize(width: 860, height: 660))
                model.requestedTab = .log
                model.previewLogs()
            }),
            ("window-settings", { model.requestedTab = .settings }),
            ("window-about", { model.requestedTab = .about }),
            ("window-idle", {
                model.requestedTab = .connection
                model.previewIdle()
            }),
        ]

        func next(after delay: TimeInterval) {
            guard !steps.isEmpty else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
                return
            }
            let step = steps.removeFirst()
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                step.1()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    capture(named: step.0, into: directory)
                    next(after: 0.1)
                }
            }
        }
        next(after: 1.4)
    }

    @MainActor
    private static func capture(named name: String, into directory: String) {
        // Match Ocelot's own window by title: the app also owns an unused
        // SwiftUI scene window, which is larger than the size filter and would
        // otherwise be captured as a blank page.
        guard let window = NSApp.windows.first(where: {
            $0.isVisible && $0.title == "Ocelot"
        }), let view = window.contentView else {
            FileHandle.standardError.write(Data("no window for \(name)\n".utf8))
            return
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: "\(directory)/\(name).png"))
    }
}
