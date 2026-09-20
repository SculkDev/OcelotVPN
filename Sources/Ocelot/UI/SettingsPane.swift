import OcelotKit
import SwiftUI

struct SettingsPane: View {
    @EnvironmentObject private var model: AppModel

    @State private var confirmUninstall = false
    @State private var uninstallReport: Uninstaller.Report?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                behaviourCard
                updatesCard
                helperCard
                toolsCard
                uninstallCard
            }
            .padding(16)
        }
        .confirmationDialog("Remove Ocelot from this Mac?",
                            isPresented: $confirmUninstall) {
            Button("Uninstall Ocelot", role: .destructive) {
                model.uninstallEverything { report in
                    uninstallReport = report
                    if report.failed.isEmpty {
                        Uninstaller.trashAppAndQuit()
                    }
                }
            }
        } message: {
            Text("This removes the background helper, your saved profiles and "
                 + "their keychain entries, then moves Ocelot to the Trash.")
        }
    }

    /// Updates are announced, never installed behind the user's back: Ocelot
    /// owns a privileged helper, and replacing that silently is a bigger
    /// promise than this app needs to make.
    @ViewBuilder
    private var updatesCard: some View {
        if model.updates.isConfigured {
            Card(padding: 14) {
                VStack(alignment: .leading, spacing: 11) {
                    SectionLabel(text: "Updates",
                                 trailing: "You have \(model.updates.currentVersion)")

                    Toggle(isOn: Binding(
                        get: { model.preferences.checkForUpdates },
                        set: { model.preferences.checkForUpdates = $0 })) {
                        settingLabel("Check for new versions",
                                     "Asks the Ocelot website once a day. Nothing "
                                     + "else is sent.")
                    }
                    .toggleStyle(.switch)

                    switch model.updates.state {
                    case .available(let release):
                        Card(padding: 10, tint: Palette.accentSoft) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Ocelot \(release.version) is available")
                                    .font(.ocelotHeadline)
                                    .foregroundStyle(Palette.ink)
                                if let notes = release.notes, let url = URL(string: notes) {
                                    Link("What's new", destination: url)
                                        .font(.ocelotBody)
                                }
                                if let url = URL(string: release.url) {
                                    ChunkyButton(title: "Download", icon: "arrow.down.circle",
                                                 tint: Palette.accent) {
                                        NSWorkspace.shared.open(url)
                                    }
                                    .frame(width: 160)
                                }
                            }
                        }
                    case .upToDate:
                        Text("Ocelot is up to date.")
                            .font(.ocelotBody)
                            .foregroundStyle(Palette.inkSoft)
                    case .noReleasesYet:
                        Text("No releases have been published yet.")
                            .font(.ocelotBody)
                            .foregroundStyle(Palette.inkFaint)
                    case .checking:
                        Text("Checking…").font(.ocelotBody)
                            .foregroundStyle(Palette.inkFaint)
                    case .failed(let message):
                        Text(message).font(.ocelotCaption)
                            .foregroundStyle(Palette.coral)
                            .fixedSize(horizontal: false, vertical: true)
                    case .idle:
                        EmptyView()
                    }

                    HStack {
                        Spacer()
                        GhostButton(title: "Check now", icon: "arrow.clockwise") {
                            Task { await model.updates.check(force: true) }
                        }
                    }
                }
            }
        }
    }

    /// Dragging the app to the Trash would leave a root launchd daemon behind,
    /// so removal is offered here instead.
    private var uninstallCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                SectionLabel(text: "Uninstall")
                Text("Removes the privileged helper, your profiles and their "
                     + "keychain entries, then moves Ocelot to the Trash.")
                    .font(.ocelotBody)
                    .foregroundStyle(Palette.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)

                if let report = uninstallReport, !report.failed.isEmpty {
                    Text("Could not remove: " + report.failed.joined(separator: ", "))
                        .font(.ocelotCaption)
                        .foregroundStyle(Palette.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Spacer()
                    GhostButton(title: "Uninstall Ocelot…", icon: "trash",
                                tint: Palette.coral) {
                        confirmUninstall = true
                    }
                }
            }
        }
    }

    private var behaviourCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionLabel(text: "Behaviour")

                Toggle(isOn: Binding(
                    get: { model.preferences.notifyOnStateChange },
                    set: { model.preferences.notifyOnStateChange = $0 })) {
                    settingLabel("Notify me on connect and disconnect",
                                 "A short banner when the tunnel comes up or goes down.")
                }
                .toggleStyle(.switch)

                Toggle(isOn: Binding(
                    get: { model.preferences.verboseLogging },
                    set: { model.preferences.verboseLogging = $0 })) {
                    settingLabel("Verbose openconnect output",
                                 "Passes --verbose. Useful when diagnosing a failure.")
                }
                .toggleStyle(.switch)

                Toggle(isOn: Binding(
                    get: { model.preferences.showInDock },
                    set: { model.preferences.showInDock = $0 })) {
                    settingLabel("Show Ocelot in the Dock",
                                 "Off by default — Ocelot lives in the menu bar.")
                }
                .toggleStyle(.switch)

                FieldRow(label: "Auto-connect", hint: "on launch") {
                    Picker("", selection: Binding(
                        get: { model.preferences.autoConnectProfileID ?? "" },
                        set: { model.preferences.autoConnectProfileID = $0.isEmpty ? nil : $0 })) {
                        Text("Nothing").font(.ocelotBody).tag("")
                        ForEach(model.profiles) { profile in
                            Text("\(profile.emoji) \(profile.displayName)")
                                .font(.ocelotBody)
                                .tag(profile.id.uuidString)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
        }
    }

    private var helperCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionLabel(text: "Privileged helper")

                HStack(spacing: 8) {
                    Image(systemName: model.installer.state.isReady
                          ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.installer.state.isReady
                                         ? Palette.mint : Palette.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.installer.state.isReady
                             ? "Installed and ready" : "Not ready")
                            .font(.ocelotBody)
                            .foregroundStyle(Palette.ink)
                        Text(model.helperVersionInstalled
                             .map { "Helper version \($0)" }
                             ?? "The helper isn't responding.")
                            .font(.ocelotCaption)
                            .foregroundStyle(Palette.inkFaint)
                    }
                    Spacer()
                    GhostButton(title: "Re-check", icon: "arrow.clockwise") {
                        model.refreshHelperStatus()
                    }
                }

                if !model.installer.state.isReady {
                    HelperSetupCard(installer: model.installer,
                                    onInstall: model.installHelper,
                                    onOpenSettings: model.installer.openLoginItemsSettings)
                }

                HStack(spacing: 8) {
                    GhostButton(title: "Open Login Items", icon: "gearshape") {
                        model.installer.openLoginItemsSettings()
                    }
                    Spacer()
                    GhostButton(title: "Remove helper", icon: "trash", tint: Palette.coral) {
                        model.uninstallHelper()
                    }
                }

                Text("openconnect needs root to create the tunnel interface and "
                     + "change routes. Ocelot keeps that work in a small helper "
                     + "process instead of running the whole app as root.")
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var toolsCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Tools in use")
                DetailRow(label: "libopenconnect",
                          value: ToolPaths.summary.openconnect, monospaced: true)
                DetailRow(label: "vpnc-script",
                          value: ToolPaths.summary.script, monospaced: true)
            }
        }
    }

    private func settingLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.ocelotBody).foregroundStyle(Palette.ink)
            Text(detail).font(.ocelotCaption).foregroundStyle(Palette.inkFaint)
        }
    }
}

struct AboutPane: View {
    @State private var openconnectVersion = "checking…"

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Mascot(mood: .happy, size: 130)

            VStack(spacing: 3) {
                Text("Ocelot")
                    .font(.ocelot(26, .bold))
                    .foregroundStyle(Palette.ink)
                Text("A friendly front end for OpenConnect")
                    .font(.ocelotBody)
                    .foregroundStyle(Palette.inkSoft)
            }

            Card(padding: 14) {
                VStack(spacing: 6) {
                    DetailRow(label: "Ocelot", value: appVersion)
                    DetailRow(label: "Helper protocol", value: OcelotIDs.helperVersion)
                    DetailRow(label: "openconnect", value: openconnectVersion)
                }
            }
            .frame(maxWidth: 380)

            Text("openconnect is © its authors and released under the LGPL 2.1. "
                 + "Ocelot just gives it a face.")
                .font(.ocelotCaption)
                .foregroundStyle(Palette.inkFaint)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { openconnectVersion = await Self.readOpenconnectVersion() }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }

    /// Straight from the linked library — Ocelot no longer runs openconnect as
    /// a subprocess, so there is nothing to ask on the command line.
    private static func readOpenconnectVersion() async -> String {
        OpenConnectLibrary.version
    }
}
