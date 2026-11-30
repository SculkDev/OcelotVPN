import OcelotKit
import SwiftUI

/// Main window's primary screen: live status on top, the selected profile's
/// settings underneath.
struct ConnectionPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.needsHelperAttention {
                    HelperSetupCard(installer: model.installer,
                                    onInstall: model.installHelper,
                                    onOpenSettings: model.installer.openLoginItemsSettings)
                }

                hero

                if model.isConnected {
                    if model.info.dnsChecked && model.info.dnsServers.isEmpty {
                        dnsWarning
                    }
                    statsPanel
                }

                if let error = model.lastErrorMessage, model.stage == .failed {
                    Card(padding: 12, tint: Palette.coralSoft) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Palette.coral)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("That didn't work")
                                    .font(.ocelotHeadline)
                                    .foregroundStyle(Palette.ink)
                                Text(error)
                                    .font(.ocelotBody)
                                    .foregroundStyle(Palette.inkSoft)
                                    .fixedSize(horizontal: false, vertical: true)
                                GhostButton(title: "Open the log", icon: "text.alignleft") {
                                    model.requestedTab = .log
                                }
                            }
                        }
                    }
                }

                if let profile = model.selectedProfile {
                    ProfileEditorView(profile: profile)
                        .id(profile.id)
                } else {
                    emptyState
                }
            }
            .padding(16)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        Card(padding: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    heroIdentity
                    Spacer(minLength: 0)
                    heroAction
                }

                VStack(alignment: .leading, spacing: 16) {
                    heroIdentity
                    heroAction
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private var heroIdentity: some View {
        HStack(alignment: .center, spacing: 16) {
            Mascot(mood: Mascot.Mood(stage: model.stage,
                                     awaitingPrompt: model.pendingPrompt != nil),
                   size: 104)

            VStack(alignment: .leading, spacing: 6) {
                Text(heroTitle)
                    .font(.ocelot(22, .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    PulseDot(color: model.stage.tint, active: model.stage.isBusy)
                    Text(model.stageDetail ?? model.stage.label)
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.inkSoft)
                }

                if model.isConnected {
                    HStack(spacing: 6) {
                        Pill(text: Fmt.duration(model.uptime),
                             color: Palette.mint, icon: "clock.fill")
                        if let transport = model.info.transport {
                            Pill(text: transport, color: Palette.mint, icon: "bolt.fill")
                        }
                        if let ip = model.info.ipv4 {
                            Pill(text: ip, color: Palette.inkSoft)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                } else if let profile = model.selectedProfile, profile.isUsable {
                    Text(profile.server)
                        .font(.ocelotLabel)
                        .foregroundStyle(Palette.inkFaint)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var heroAction: some View {
        VStack(spacing: 8) {
            connectButton.frame(width: 172)
            if model.isConnected, let profile = model.activeProfile {
                Text("via \(profile.proto.shortName)")
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.inkFaint)
            }
        }
    }

    private var heroTitle: String {
        if let active = model.activeProfile, model.stage != .idle { return active.displayName }
        return model.selectedProfile?.displayName ?? "Ocelot"
    }

    private var connectButton: some View {
        Group {
            if model.stage == .idle || model.stage == .failed {
                ChunkyButton(title: "Connect", icon: "power", tint: Palette.accent) {
                    if let profile = model.selectedProfile { model.connect(profile) }
                }
                .disabled(model.selectedProfile?.isUsable != true)
                .opacity(model.selectedProfile?.isUsable == true ? 1 : 0.5)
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

    /// A tunnel that carries traffic but resolves no names looks "connected"
    /// everywhere else in the UI, so it needs saying out loud.
    private var dnsWarning: some View {
        Card(padding: 12, tint: Palette.coralSoft) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "network.slash")
                    .foregroundStyle(Palette.coral)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Connected, but DNS was not configured")
                        .font(.ocelotHeadline)
                        .foregroundStyle(Palette.ink)
                    Text("macOS has no resolvers for "
                         + (model.info.interfaceName ?? "this tunnel")
                         + ". Traffic will route, but names on the VPN won't "
                         + "resolve. Either the server pushed no DNS servers, or "
                         + "vpnc-script could not apply them.")
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    GhostButton(title: "Open the log", icon: "text.alignleft") {
                        model.requestedTab = .log
                    }
                }
            }
        }
    }

    // MARK: - Stats

    private var statsPanel: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Throughput",
                             trailing: model.info.interfaceName ?? "")

                HStack(spacing: 14) {
                    StatTile(icon: "arrow.down", label: "Download",
                             value: Fmt.rate(model.rxRate),
                             detail: "\(Fmt.bytes(model.stats.rxBytes)) · "
                                   + "\(model.stats.rxPackets) packets",
                             tint: Palette.mint)
                    StatTile(icon: "arrow.up", label: "Upload",
                             value: Fmt.rate(model.txRate),
                             detail: "\(Fmt.bytes(model.stats.txBytes)) · "
                                   + "\(model.stats.txPackets) packets",
                             tint: Palette.lavender)
                    StatTile(icon: "clock", label: "Uptime",
                             value: Fmt.duration(model.uptime),
                             detail: model.info.sessionExpiry.map { "expires \($0)" },
                             tint: Palette.accent)
                }

                ThroughputChart(rxSamples: model.rxSamples,
                                txSamples: model.txSamples,
                                height: 64)
                .padding(.vertical, 4)
                .background {
                    RoundedRectangle(cornerRadius: Metrics.radiusSmall)
                        .fill(Palette.surface)
                }

                Divider().overlay(Palette.stroke)

                VStack(spacing: 5) {
                    DetailRow(label: "IPv4 address", value: model.info.ipv4, monospaced: true)
                    DetailRow(label: "IPv6 address", value: model.info.ipv6, monospaced: true)
                    DetailRow(label: "Interface", value: model.info.interfaceName)
                    DetailRow(label: "DNS servers",
                              value: model.info.dnsServers.isEmpty
                                  ? (model.info.dnsChecked ? "none applied" : nil)
                                  : model.info.dnsServers.joined(separator: ", "),
                              monospaced: true)
                    if !model.info.searchDomains.isEmpty {
                        DetailRow(label: "Search domains",
                                  value: model.info.searchDomains.joined(separator: ", "))
                    }
                    if model.info.dnsChecked && !model.info.dnsServers.isEmpty
                        && !model.info.dnsIsPrimary {
                        DetailRow(label: "DNS scope", value: "split — search domains only")
                    }
                    DetailRow(label: "Cipher", value: model.info.cipher, monospaced: true)
                    DetailRow(label: "Session expires", value: model.info.sessionExpiry)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Mascot(mood: .sleepy, size: 90)
            Text("No profile selected")
                .font(.ocelotHeadline)
                .foregroundStyle(Palette.ink)
            Text("Add a profile to tell Ocelot which VPN to dial.")
                .font(.ocelotBody)
                .foregroundStyle(Palette.inkSoft)
            ChunkyButton(title: "New profile", icon: "plus", tint: Palette.accent) {
                _ = model.addProfile()
            }
            .frame(width: 180)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}
