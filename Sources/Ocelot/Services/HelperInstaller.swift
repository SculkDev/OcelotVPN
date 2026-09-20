import Foundation
import OcelotKit
import ServiceManagement

/// Registers and unregisters the privileged helper through `SMAppService`.
///
/// `SMAppService` needs the daemon's launchd plist at
/// `Contents/Library/LaunchDaemons/<label>.plist` inside the app bundle, and
/// both binaries signed by the same team.
@MainActor
final class HelperInstaller: ObservableObject {
    enum State: Equatable {
        case notInstalled
        case needsApproval
        case installed
        case requiresUpdate(installed: String)
        case unavailable(String)

        var isReady: Bool { self == .installed }
    }

    @Published private(set) var state: State = .notInstalled
    @Published private(set) var lastError: String?

    private var service: SMAppService {
        SMAppService.daemon(plistName: OcelotIDs.daemonPlistName)
    }

    func refresh(installedVersion: String?) {
        switch service.status {
        case .notRegistered:
            state = .notInstalled
        case .enabled:
            if let installedVersion, installedVersion != OcelotIDs.helperVersion {
                state = .requiresUpdate(installed: installedVersion)
            } else {
                state = .installed
            }
        case .requiresApproval:
            state = .needsApproval
        case .notFound:
            // Either the launchd plist really is missing, or macOS declined to
            // look at it because the bundle is not Developer ID signed.
            state = .unavailable(
                "macOS won't register the helper from this build. That usually "
                + "means the app isn't signed with a Developer ID — run "
                + "`make install-helper-dev` to register it manually, or sign "
                + "the app and move it to /Applications.")
        @unknown default:
            state = .unavailable("Unknown helper status.")
        }
    }

    /// Prompts for admin approval and registers the daemon.
    func install() {
        lastError = nil
        do {
            try service.register()
            refresh(installedVersion: nil)
            if state == .needsApproval { openLoginItemsSettings() }
        } catch let error as NSError {
            // Code 1 is "Operation not permitted", which in practice means the
            // user has not approved the item yet, or signing is wrong.
            if error.code == 1 {
                state = .needsApproval
                openLoginItemsSettings()
            } else {
                lastError = describe(error)
                state = .unavailable(describe(error))
            }
        }
    }

    func uninstall() {
        lastError = nil
        do {
            try service.unregister()
            state = .notInstalled
        } catch let error as NSError {
            lastError = describe(error)
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func describe(_ error: NSError) -> String {
        switch error.code {
        case 1:
            return "macOS has not approved the helper yet. Enable Ocelot under "
                 + "Login Items & Extensions in System Settings."
        case 2:
            return "The helper's launchd plist is missing from the app bundle."
        case 108:
            return "The helper's code signature doesn't match the app. Both must "
                 + "be signed with the same Developer ID."
        default:
            return "\(error.localizedDescription) (code \(error.code))"
        }
    }
}
