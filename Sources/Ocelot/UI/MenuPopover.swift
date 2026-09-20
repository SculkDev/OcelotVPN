import OcelotKit
import SwiftUI

/// The menu bar popover: status at a glance, one big button, and the profile
/// list. Everything else lives in the main window.
struct MenuPopover: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            header

            if model.needsHelperAttention {
                HelperSetupCard(installer: model.installer,
                                onInstall: model.installHelper,
                                onOpenSettings: model.installer.openLoginItemsSettings)
            }

            if let prompt = model.pendingPrompt { promptHandoff(prompt) }
            if model.isConnected { liveCard }
            if let error = model.lastErrorMessage, model.stage == .failed { errorCard(error) }

            primaryButton
            profileList
            footer
        }
        .padding(12)
        .frame(width: Metrics.popoverWidth)
        .background(Palette.surface)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Mascot(mood: Mascot.Mood(stage: model.stage,
                                     awaitingPrompt: model.pendingPrompt != nil),
                   size: 58)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.activeProfile?.displayName ?? "Ocelot")
                    .font(.ocelotTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    PulseDot(color: model.stage.tint, active: model.stage.isBusy)
                    Text(model.stageDetail ?? model.stage.label)
                        .font(.ocelotLabel)
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(1)
                }

                if model.isConnected {
                    Text(Fmt.duration(model.uptime))
                        .font(.ocelotLabel.monospacedDigit())
                        .foregroundStyle(Palette.mint)
                }
            }

            Spacer(minLength: 0)

            VStack(spacing: 2) {
                GhostButton(icon: "macwindow") { showMainWindow() }
                    .help("Open the Ocelot window")
                GhostButton(icon: "gearshape") { showMainWindow(tab: .settings) }
                    .help("Settings")
            }
        }
    }

    // MARK: - Live stats

    private var liveCard: some View {
        Card(padding: 11) {
            VStack(spacing: 9) {
                HStack(spacing: 0) {
                    StatTile(icon: "arrow.down",
                             label: "Down",
                             value: Fmt.rate(model.rxRate),
                             detail: Fmt.bytes(model.stats.rxBytes) + " total",
                             tint: Palette.mint)
                    StatTile(icon: "arrow.up",
                             label: "Up",
                             value: Fmt.rate(model.txRate),
                             detail: Fmt.bytes(model.stats.txBytes) + " total",
                             tint: Palette.lavender)
                }

                ThroughputChart(rxSamples: model.rxSamples,
                                txSamples: model.txSamples,
                                height: 38)

                Divider().overlay(Palette.stroke)

                VStack(spacing: 4) {
                    DetailRow(label: "IP address", value: model.info.ipv4, monospaced: true)
                    if let v6 = model.info.ipv6 {
                        DetailRow(label: "IPv6", value: v6, monospaced: true)
                    }
                    DetailRow(label: "Interface", value: model.info.interfaceName)
                    if model.info.dnsChecked {
                        DetailRow(label: "DNS",
                                  value: model.info.dnsServers.isEmpty
                                      ? "none applied"
                                      : model.info.dnsServers.joined(separator: ", "),
                                  monospaced: true)
                    }
                }

                HStack(spacing: 5) {
                    if let transport = model.info.transport {
                        Pill(text: transport, color: Palette.mint, icon: "bolt.fill")
                    }
                    if let profile = model.activeProfile {
                        Pill(text: profile.proto.shortName, color: Palette.inkSoft)
                    }
                    if model.info.dnsChecked && model.info.dnsServers.isEmpty {
                        Pill(text: "No DNS", color: Palette.coral,
                             icon: "exclamationmark.triangle.fill")
                    }
                    Spacer()
                }
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        Card(padding: 10, tint: Palette.coralSoft) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.coral)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    GhostButton(title: "Show log", icon: "text.alignleft") {
                        showMainWindow(tab: .log)
                    }
                }
            }
        }
    }

    /// The sheet itself lives in the main window — a popover closes as soon as
    /// you click anywhere else, which is a poor place to type a password.
    private func promptHandoff(_ prompt: PromptRequest) -> some View {
        Card(padding: 10, tint: Palette.accentSoft) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "questionmark.bubble.fill")
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text("The server is asking a question")
                        .font(.ocelotHeadline)
                        .foregroundStyle(Palette.ink)
                    Text(prompt.label)
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(2)
                    GhostButton(title: "Answer it", icon: "arrow.up.forward.app") {
                        showMainWindow()
                    }
                }
            }
        }
    }

    // MARK: - Primary action

    private var primaryButton: some View {
        Group {
            if model.stage == .idle || model.stage == .failed {
                ChunkyButton(title: connectTitle,
                             icon: "power",
                             tint: model.profiles.isEmpty ? Palette.inkFaint : Palette.accent) {
                    if model.profiles.isEmpty {
                        showMainWindow()
                    } else {
                        model.connectSelected()
                    }
                }
            } else {
                ChunkyButton(title: model.isConnected ? "Disconnect" : "Cancel",
                             icon: model.isConnected ? "power" : "xmark",
                             tint: model.isConnected ? Palette.coral : Palette.inkSoft,
                             busy: model.stage.isBusy && !model.isConnected) {
                    model.disconnect()
                }
            }
        }
    }

    private var connectTitle: String {
        if model.profiles.isEmpty { return "Add your first profile" }
        let name = model.selectedProfile?.displayName ?? "VPN"
        return "Connect to \(name)"
    }

    // MARK: - Profiles

    @ViewBuilder
    private var profileList: some View {
        if !model.profiles.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Profiles", trailing: "\(model.profiles.count)")
                VStack(spacing: 3) {
                    ForEach(Array(model.profiles.enumerated()), id: \.element.id) { index, profile in
                        ProfileMenuRow(profile: profile,
                                       index: index,
                                       isSelected: profile.id == model.selectedProfileID,
                                       isActive: profile.id == model.activeProfileID,
                                       stage: model.stage) {
                            model.selectedProfileID = profile.id
                            if model.stage == .idle || model.stage == .failed {
                                model.connect(profile)
                            }
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            GhostButton(title: "Add profile", icon: "plus") {
                _ = model.addProfile()
                showMainWindow()
            }
            Spacer()
            GhostButton(icon: "info.circle") { showMainWindow(tab: .about) }
                .help("About Ocelot")
            GhostButton(icon: "power.circle", tint: Palette.inkFaint) {
                NSApp.terminate(nil)
            }
            .help("Quit Ocelot")
        }
    }

    private func showMainWindow(tab: MainTab? = nil) {
        if let tab { model.requestedTab = tab }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// One compact row in the popover's profile list.
private struct ProfileMenuRow: View {
    let profile: Profile
    let index: Int
    let isSelected: Bool
    let isActive: Bool
    let stage: VPNStage
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(profile.emoji)
                    .font(.system(size: 14))
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.displayName)
                        .font(.ocelot(12.5, isSelected ? .semibold : .regular))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(profile.server.isEmpty ? "No server set" : profile.server)
                        .font(.ocelotCaption)
                        .foregroundStyle(Palette.inkFaint)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if isActive {
                    PulseDot(color: stage.tint, active: stage.isBusy, size: 6)
                } else if index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.ocelotCaption)
                        .foregroundStyle(hovering ? Palette.inkSoft : Palette.inkFaint.opacity(0.6))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radiusSmall, style: .continuous)
                    .fill(background)
            }
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(Palette.accent)
                        .frame(width: 2.5, height: 18)
                        .offset(x: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .modifier(NumberShortcut(number: index < 9 ? index + 1 : nil))
    }

    private var background: Color {
        if isActive { return stage.softTint }
        if hovering { return Palette.cardHover }
        if isSelected { return Palette.accentSoft.opacity(0.7) }
        return .clear
    }
}

/// Applies ⌘1…⌘9 to the first nine profiles and nothing to the rest.
private struct NumberShortcut: ViewModifier {
    let number: Int?

    func body(content: Content) -> some View {
        if let number, let character = "\(number)".first {
            content.keyboardShortcut(KeyEquivalent(character), modifiers: .command)
        } else {
            content
        }
    }
}
