import AppKit
import Foundation
import OcelotKit

/// Removes everything Ocelot installed.
///
/// Dragging the app to the Trash is not enough: a privileged launchd daemon is
/// registered outside the bundle, and secrets live in the keychain. Shipping
/// software that leaves a root service behind is not acceptable, so this is a
/// first-class action rather than a support-page instruction.
@MainActor
enum Uninstaller {
    struct Report {
        var removed: [String] = []
        var failed: [String] = []
    }

    /// Everything except the app bundle itself, which the caller trashes last.
    static func removeSupportingFiles(profiles: [Profile]) -> Report {
        var report = Report()

        for profile in profiles {
            Keychain.removeAll(for: profile.id)
        }
        report.removed.append("Saved passwords and token secrets")

        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory,
                                       in: .userDomainMask).first?
            .appendingPathComponent("Ocelot", isDirectory: true)
        if let support, fileManager.fileExists(atPath: support.path) {
            do {
                try fileManager.removeItem(at: support)
                report.removed.append("Profiles")
            } catch {
                report.failed.append("Profiles (\(error.localizedDescription))")
            }
        }

        UserDefaults.standard.removePersistentDomain(forName: OcelotIDs.appBundleID)
        report.removed.append("Preferences")
        return report
    }

    /// Moves the running app to the Trash and quits.
    ///
    /// The bundle cannot delete itself while it is running, but macOS is happy
    /// to move it; the process keeps running from the Trash until it exits.
    static func trashAppAndQuit() {
        let bundle = Bundle.main.bundleURL
        NSWorkspace.shared.recycle([bundle]) { _, error in
            if let error {
                NSLog("Ocelot: could not move the app to the Trash: %@",
                      error.localizedDescription)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.terminate(nil)
            }
        }
    }
}
