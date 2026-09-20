import OcelotKit
import SwiftUI

/// Onboarding for the privileged helper. openconnect needs root to create the
/// tun device and rewrite routes, so this is the one unavoidable ceremony.
struct HelperSetupCard: View {
    @ObservedObject var installer: HelperInstaller
    var onInstall: () -> Void
    var onOpenSettings: () -> Void

    var body: some View {
        Card(padding: 14, tint: tint) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                    Text(title)
                        .font(.ocelotHeadline)
                        .foregroundStyle(Palette.ink)
                }

                Text(message)
                    .font(.ocelotBody)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)

                if let error = installer.lastError {
                    Text(error)
                        .font(.ocelotCaption)
                        .foregroundStyle(Palette.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if needsInstall {
                        ChunkyButton(title: "Install helper",
                                     icon: "lock.shield.fill",
                                     tint: accent, action: onInstall)
                            .frame(width: 150)
                    }
                    if installer.state == .needsApproval {
                        GhostButton(title: "Open Login Items",
                                    icon: "gearshape.fill", action: onOpenSettings)
                    }
                }
            }
        }
    }

    private var needsInstall: Bool {
        switch installer.state {
        case .notInstalled, .needsApproval, .requiresUpdate: return true
        case .installed, .unavailable: return false
        }
    }

    private var title: String {
        switch installer.state {
        case .notInstalled:   return "One-time setup"
        case .needsApproval:  return "Waiting for your approval"
        case .requiresUpdate: return "Helper needs an update"
        case .installed:      return "Helper ready"
        case .unavailable:    return "Helper unavailable"
        }
    }

    private var message: String {
        switch installer.state {
        case .notInstalled:
            return "Ocelot installs a small background service that runs openconnect "
                 + "with the privileges it needs. You'll be asked to approve it once."
        case .needsApproval:
            return "macOS is holding the helper until you allow it. Enable Ocelot "
                 + "under Login Items & Extensions, then come back."
        case .requiresUpdate(let installed):
            return "The installed helper is version \(installed), but this app expects "
                 + "\(OcelotIDs.helperVersion). Re-install to update it."
        case .installed:
            return "Everything is in place."
        case .unavailable(let reason):
            return reason
        }
    }

    private var icon: String {
        switch installer.state {
        case .installed:     return "checkmark.seal.fill"
        case .unavailable:   return "exclamationmark.triangle.fill"
        case .needsApproval: return "hand.raised.fill"
        default:             return "lock.shield.fill"
        }
    }

    private var accent: Color {
        switch installer.state {
        case .installed:   return Palette.mint
        case .unavailable: return Palette.coral
        default:           return Palette.accent
        }
    }

    private var tint: Color {
        switch installer.state {
        case .installed:   return Palette.mintSoft
        case .unavailable: return Palette.coralSoft
        default:           return Palette.accentSoft
        }
    }
}
