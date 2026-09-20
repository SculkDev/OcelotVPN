import AppKit
import Combine
import Foundation
import OcelotKit
import UserNotifications

/// Single source of truth for the UI. Owns the profile list, the live
/// connection state, and the conversation with the privileged helper.
@MainActor
final class AppModel: ObservableObject {
    /// Posted once a tunnel has finished coming down, so a pending quit can
    /// stop waiting.
    static let didReachIdle = Notification.Name("org.openconnect.Ocelot.didReachIdle")

    /// The window, the menu bar item and the popover are created by AppKit at
    /// different moments, so they share one instance rather than each holding a
    /// copy of the connection state.
    static let shared = AppModel()

    /// Raised when something needs the user to look at the window.
    static let needsAttention = Notification.Name("org.openconnect.Ocelot.needsAttention")

    // Profiles
    @Published var profiles: [Profile] = []
    @Published var selectedProfileID: UUID?

    // Live connection
    @Published private(set) var stage: VPNStage = .idle
    @Published private(set) var stageDetail: String?
    @Published private(set) var info = ConnInfo()
    @Published private(set) var stats = ConnStats()
    @Published private(set) var rxSamples: [Double] = Array(repeating: 0, count: 40)
    @Published private(set) var txSamples: [Double] = Array(repeating: 0, count: 40)
    @Published private(set) var rxRate: Double = 0
    @Published private(set) var txRate: Double = 0
    @Published private(set) var connectedSince: Date?
    @Published private(set) var uptime: TimeInterval = 0
    @Published private(set) var activeProfileID: UUID?

    // Interaction
    @Published var requestedTab: MainTab = .connection
    @Published var pendingPrompt: PromptRequest?
    @Published private(set) var logs: [LogEntry] = []
    @Published var lastErrorMessage: String?
    @Published private(set) var helperVersionInstalled: String?

    let preferences = Preferences()
    let installer = HelperInstaller()
    let updates = UpdateChecker()

    private let client = VPNClient()
    private var previousStats: (stats: ConnStats, at: Date)?
    private var ticker: AnyCancellable?
    private var notificationsAuthorized = false
    private static let maxLogLines = 2000

    var activeProfile: Profile? {
        profiles.first { $0.id == activeProfileID }
    }

    var selectedProfile: Profile? {
        profiles.first { $0.id == selectedProfileID }
    }

    /// Whether to put the helper setup card in front of the user. A helper that
    /// answers but reports an older version still needs attention — it speaks an
    /// older wire format, so leaving it be means missing events.
    var needsHelperAttention: Bool {
        if case .requiresUpdate = installer.state { return true }
        return !installer.state.isReady && helperVersionInstalled == nil
    }

    var isBusy: Bool { stage.isBusy }
    var isConnected: Bool { stage == .connected }

    // MARK: - Setup

    init() {
        profiles = ProfileStore.load()
        selectedProfileID = profiles.first?.id

        client.onEvent = { [weak self] event in self?.handle(event) }
        client.onConnectionProblem = { [weak self] message in
            // The helper exits when idle, so a dropped link is only worth
            // surfacing while we believe a tunnel is up.
            guard let self, stage != .idle else { return }
            append(log: LogEntry(date: Date(), level: .warning,
                                 text: "Helper connection: \(message)"))
        }

        startTicker()
        refreshHelperStatus()
        requestNotificationAuthorization()

        if preferences.checkForUpdates, updates.isConfigured {
            Task { await updates.check() }
        }
    }

    func refreshHelperStatus() {
        client.fetchHelperVersion { [weak self] version in
            guard let self else { return }
            helperVersionInstalled = version
            installer.refresh(installedVersion: version)

            // A helper from an earlier build stays resident for as long as this
            // app holds a connection, so it would never be replaced. Retiring it
            // while idle is safe — launchd starts the current one on demand.
            if let version, version != OcelotIDs.helperVersion, stage == .idle {
                append(log: LogEntry(date: Date(), level: .info,
                                     text: "Retiring helper \(version); "
                                         + "this build expects \(OcelotIDs.helperVersion)."))
                client.restartHelper { [weak self] in
                    self?.helperVersionInstalled = nil
                    // Do not re-check immediately: that would start the helper
                    // again for no reason. The next connect picks it up.
                    self?.installer.refresh(installedVersion: nil)
                }
            }
        }
    }

    private func startTicker() {
        ticker = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                if let connectedSince { uptime = Date().timeIntervalSince(connectedSince) }
                // Decay the sparkline when no stats arrive, so a quiet tunnel
                // slides back to zero instead of holding a stale peak.
                if stage == .connected, let last = previousStats,
                   Date().timeIntervalSince(last.at) > 4 {
                    pushSample(rx: 0, tx: 0)
                }
            }
    }

    // MARK: - Profile management

    func addProfile(_ profile: Profile = Profile()) -> UUID {
        var new = profile
        if new.name.isEmpty { new.name = "New profile" }
        profiles.append(new)
        selectedProfileID = new.id
        persist()
        return new.id
    }

    func update(_ profile: Profile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        persist()
    }

    func delete(_ profile: Profile) {
        profiles.removeAll { $0.id == profile.id }
        Keychain.removeAll(for: profile.id)
        if selectedProfileID == profile.id { selectedProfileID = profiles.first?.id }
        persist()
    }

    func duplicate(_ profile: Profile) {
        var copy = profile
        copy.id = UUID()
        copy.name = profile.displayName + " copy"
        copy.hasSavedPassword = false
        copy.hasSavedTokenSecret = false
        profiles.append(copy)
        selectedProfileID = copy.id
        persist()
    }

    func persist() {
        ProfileStore.save(profiles)
    }

    // MARK: - Connecting

    func connect(_ profile: Profile) {
        guard profile.isUsable else {
            lastErrorMessage = "This profile has no server address yet."
            return
        }
        guard installer.state.isReady || helperVersionInstalled != nil else {
            lastErrorMessage = "The privileged helper isn't installed yet."
            installer.refresh(installedVersion: helperVersionInstalled)
            return
        }
        guard let scriptPath = ToolPaths.vpncScript else {
            lastErrorMessage = "Couldn't find vpnc-script. Run `make vpnc-script`."
            return
        }

        lastErrorMessage = nil
        logs.removeAll()
        stats = ConnStats()
        previousStats = nil
        info = ConnInfo()
        rxSamples = Array(repeating: 0, count: 40)
        txSamples = Array(repeating: 0, count: 40)
        activeProfileID = profile.id
        setStage(.launching, detail: "Starting up")

        let request = ConnectRequest(
            server: profile.server,
            proto: profile.proto,
            username: profile.username.isEmpty ? nil : profile.username,
            password: Keychain.get(profile.id, kind: .password),
            authgroup: profile.authgroup.isEmpty ? nil : profile.authgroup,
            trustedCerts: profile.trustedCerts,
            tokenMode: profile.tokenMode,
            tokenSecret: Keychain.get(profile.id, kind: .tokenSecret),
            extraArguments: profile.extraArguments,
            disableDTLS: profile.disableDTLS,
            verbose: preferences.verboseLogging,
            dnsMode: profile.dnsMode,
            scriptPath: scriptPath)

        client.connect(request) { [weak self] failure in
            guard let self, let failure else { return }
            lastErrorMessage = failure
            setStage(.failed, detail: failure)
        }
    }

    func connectSelected() {
        if let profile = selectedProfile ?? profiles.first { connect(profile) }
    }

    func disconnect() {
        guard stage != .idle else { return }
        setStage(.disconnecting, detail: "Closing the tunnel")
        client.disconnect()
    }

    func toggleConnection() {
        if stage == .idle || stage == .failed {
            connectSelected()
        } else {
            disconnect()
        }
    }

    // MARK: - Prompts

    func answerPrompt(_ prompt: PromptRequest, with response: String) {
        client.answer(promptID: prompt.id, response: response)
        if pendingPrompt?.id == prompt.id { pendingPrompt = nil }
        setStage(.authenticating, detail: "Signing in")
    }

    func cancelPrompt() {
        pendingPrompt = nil
        disconnect()
    }

    /// Accepts a server certificate and remembers the pin on the profile.
    func trustCertificate(_ prompt: PromptRequest, remember: Bool) {
        if remember, let pin = prompt.certPin,
           let id = activeProfileID,
           var profile = profiles.first(where: { $0.id == id }),
           !profile.trustedCerts.contains(pin) {
            profile.trustedCerts.append(pin)
            update(profile)
        }
        answerPrompt(prompt, with: "yes")
    }

    // MARK: - Helper install

    func installHelper() {
        installer.install()
        // Registration is asynchronous from our point of view; re-check shortly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.refreshHelperStatus()
        }
    }

    func uninstallHelper() {
        client.uninstallHelper { [weak self] in
            self?.installer.uninstall()
            self?.helperVersionInstalled = nil
        }
    }

    /// Removes the helper, the secrets and the settings, then trashes the app.
    /// Anything that fails is reported rather than silently skipped — a
    /// half-removed root daemon is exactly what must not happen quietly.
    func uninstallEverything(completion: @escaping (Uninstaller.Report) -> Void) {
        disconnect()

        client.uninstallHelper { [weak self] in
            guard let self else { return }
            installer.uninstall()
            helperVersionInstalled = nil

            var report = Uninstaller.removeSupportingFiles(profiles: profiles)
            if let error = installer.lastError {
                report.failed.append("Privileged helper (\(error))")
            } else {
                report.removed.append("Privileged helper")
            }
            profiles = []
            completion(report)
        }
    }

    // MARK: - Events from the helper

    private func handle(_ event: HelperEvent) {
        switch event {
        case .stage(let stage, let detail):
            setStage(stage, detail: detail)

        case .log(let entry):
            append(log: entry)

        case .stats(let newStats):
            apply(stats: newStats)

        case .info(let newInfo):
            info = newInfo

        case .prompt(let prompt):
            pendingPrompt = prompt
            notify(title: "Ocelot needs you", body: prompt.label)
            NSApp.requestUserAttention(.informationalRequest)
            NotificationCenter.default.post(name: Self.needsAttention, object: nil)

        case .banner(let text):
            append(log: LogEntry(date: Date(), level: .info, text: text))

        case .terminated(let code, let reason):
            if let reason {
                lastErrorMessage = reason
                append(log: LogEntry(date: Date(), level: .error, text: reason))
            }
            append(log: LogEntry(date: Date(), level: .info,
                                 text: "openconnect finished (status \(code))"))
            pendingPrompt = nil
            connectedSince = nil
            previousStats = nil
        }
    }

    private func setStage(_ newStage: VPNStage, detail: String?) {
        let previous = stage
        stage = newStage
        stageDetail = detail

        switch newStage {
        case .connected:
            if connectedSince == nil {
                connectedSince = Date()
                uptime = 0
            }
            if previous != .connected {
                notify(title: "Connected", body: connectedSubtitle)
                if var profile = activeProfile {
                    profile.lastConnected = Date()
                    update(profile)
                }
            }
        case .idle:
            connectedSince = nil
            uptime = 0
            activeProfileID = nil
            rxRate = 0
            txRate = 0
            if previous == .connected || previous == .disconnecting {
                notify(title: "Disconnected", body: "The tunnel is closed.")
            }
            NotificationCenter.default.post(name: Self.didReachIdle, object: nil)
        case .failed:
            connectedSince = nil
            notify(title: "Couldn't connect", body: detail ?? "Check the log for details.")
        default:
            break
        }
    }

    private var connectedSubtitle: String {
        let name = activeProfile?.displayName ?? "VPN"
        if let ip = info.ipv4 { return "\(name) — \(ip)" }
        return name
    }

    private func append(log entry: LogEntry) {
        logs.append(entry)
        if logs.count > Self.maxLogLines {
            logs.removeFirst(logs.count - Self.maxLogLines)
        }
    }

    private func apply(stats newStats: ConnStats) {
        let now = Date()
        if let previous = previousStats {
            let elapsed = now.timeIntervalSince(previous.at)
            if elapsed > 0.2 {
                // openconnect's counters reset if the session restarts.
                let rxDelta = newStats.rxBytes >= previous.stats.rxBytes
                    ? newStats.rxBytes - previous.stats.rxBytes : newStats.rxBytes
                let txDelta = newStats.txBytes >= previous.stats.txBytes
                    ? newStats.txBytes - previous.stats.txBytes : newStats.txBytes
                rxRate = Double(rxDelta) / elapsed
                txRate = Double(txDelta) / elapsed
                pushSample(rx: rxRate, tx: txRate)
            }
        }
        previousStats = (newStats, now)
        stats = newStats
    }

    private func pushSample(rx: Double, tx: Double) {
        rxSamples.removeFirst()
        rxSamples.append(rx)
        txSamples.removeFirst()
        txSamples.append(tx)
        if rx == 0 && tx == 0 { rxRate = 0; txRate = 0 }
    }

    // MARK: - Notifications

    private func requestNotificationAuthorization() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
                Task { @MainActor in self?.notificationsAuthorized = granted }
            }
    }

    private func notify(title: String, body: String) {
        guard preferences.notifyOnStateChange, notificationsAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Design gallery support

    /// Drives the offscreen render in ``DesignGallery``. The shipping UI has no
    /// other way to reach these states without a live server.
    func previewConnected(profileID: UUID) {
        activeProfileID = profileID
        connectedSince = Date().addingTimeInterval(-3_732)
        uptime = 3_732
        var preview = ConnInfo()
        preview.ipv4 = "10.44.18.207"
        preview.ipv6 = "fd00:1234:5678::a2"
        preview.interfaceName = "utun6"
        preview.transport = "DTLS"
        preview.cipher = "TLS_AES_256_GCM_SHA384"
        preview.dnsServers = ["10.44.0.53", "10.44.0.54"]
        preview.searchDomains = ["corp.example.com"]
        preview.dnsIsPrimary = true
        preview.dnsChecked = true
        info = preview
        stats = ConnStats(rxBytes: 148_233_216, txBytes: 12_884_901,
                          rxPackets: 118_402, txPackets: 41_337)
        rxRate = 1_248_000
        txRate = 184_000
        rxSamples = Self.previewSpikes(peak: 1_400_000, at: [0, 9, 26])
        txSamples = Self.previewSpikes(peak: 220_000, at: [1, 10, 27])
        stage = .connected
        stageDetail = nil
    }

    /// Idle with a few bursts — the shape real traffic actually has, and the
    /// one that exposes charting bugs a smooth curve hides. A spike at index 0
    /// is deliberate: that is the case that was drawn wrong.
    private static func previewSpikes(peak: Double, at indices: [Int]) -> [Double] {
        var samples = [Double](repeating: 0, count: 40)
        for index in indices where index < samples.count {
            samples[index] = peak
            if index > 0 { samples[index - 1] = peak * 0.25 }
            if index + 1 < samples.count { samples[index + 1] = peak * 0.3 }
        }
        return samples
    }

    /// Replaces the on-disk profiles in memory only, for screenshots.
    func installGalleryFixtures() {
        profiles = [
            Profile(name: "Work VPN", server: "vpn.corp.example.com",
                    proto: .anyconnect, username: "eduard", tokenMode: .totp,
                    hasSavedPassword: true,
                    trustedCerts: ["pin-sha256:8dK2mGz1qP0rW5tYvB7nXcQeR4sLu9AhJfN3oVzT6Ik="],
                    emoji: "🏢"),
            Profile(name: "Lab", server: "lab.example.net",
                    proto: .fortinet, username: "root", disableDTLS: true, emoji: "🔬"),
        ]
        selectedProfileID = profiles.first?.id
    }

    func previewIdle() {
        stage = .idle
        stageDetail = nil
        activeProfileID = nil
        lastErrorMessage = nil
        connectedSince = nil
        logs = []
    }

    func previewLogs() {
        let lines: [(LogEntry.Level, String)] = [
            (.debug, "$ openconnect --protocol=anyconnect --user=eduard vpn.corp.example.com"),
            (.info, "Connected to 198.51.100.24:443"),
            (.info, "SSL negotiation with vpn.corp.example.com"),
            (.info, "Connected to HTTPS on vpn.corp.example.com with ciphersuite "
                  + "(TLS1.3)-(ECDHE-X25519)-(RSA-PSS-RSAE-SHA256)-(AES-256-GCM)"),
            (.warning, "WARNING: Server sent a deprecated compression type"),
            (.info, "Got CONNECT response: HTTP/1.1 200 OK"),
            (.info, "CSTP connected. DPD 30, Keepalive 20"),
            (.info, "Configured as 10.44.18.207 + fd00:1234:5678::a2, "
                  + "with SSL connected and DTLS established"),
            (.error, "Failed to bind local UDP socket: Address already in use"),
            (.info, "Session authentication will expire at Mon, 22 Sep 2025 09:14:02 CEST"),
        ]
        var stamp = Date().addingTimeInterval(-60)
        logs = lines.map { level, text in
            stamp = stamp.addingTimeInterval(3)
            return LogEntry(date: stamp, level: level, text: text)
        }
    }

    func previewFailed(message: String) {
        stage = .failed
        stageDetail = message
        lastErrorMessage = message
    }

    // MARK: - Log export

    func logText() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return logs.map { "\(formatter.string(from: $0.date))  \($0.text)" }
            .joined(separator: "\n")
    }
}
