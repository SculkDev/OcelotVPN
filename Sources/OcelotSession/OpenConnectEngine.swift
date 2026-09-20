import COpenConnect
import Foundation
import OcelotKit

/// Runs a VPN session **inside this process** using libopenconnect, rather than
/// spawning the `openconnect` command and reading its output.
///
/// Everything the old subprocess driver had to infer is now first-hand:
/// authentication forms arrive as structures, log lines carry their real
/// severity, statistics come as a struct, the certificate check is a callback,
/// and the addresses and DNS servers the server pushed are readable directly.
///
/// libopenconnect is not thread safe, so every call into it happens on the one
/// thread that owns the session. The only exception is the command pipe, which
/// exists precisely so another thread can interrupt the main loop.
public final class OpenConnectEngine {
    private let request: ConnectRequest
    private let emit: (HelperEvent) -> Void

    private var vpninfo: OpaquePointer?
    private var commandFD: Int32 = -1
    private var thread: Thread?

    private let lock = NSLock()
    private var stage: VPNStage = .idle
    private var info = ConnInfo()
    private var running = false
    private var cancelling = false
    private var loggedOut = false
    private var usedSavedPassword = false

    // Coordination with the UI while a form is waiting for input.
    private let answerSemaphore = DispatchSemaphore(value: 0)
    private var awaitedPromptID: String?
    private var answerValue: String?

    private var statsTimer: DispatchSourceTimer?
    private let timerQueue = DispatchQueue(label: "org.openconnect.Ocelot.stats")

    public init(request: ConnectRequest, emit: @escaping (HelperEvent) -> Void) {
        self.request = request
        self.emit = emit
    }

    public var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    // MARK: - Lifecycle

    public func start() throws {
        try PathValidator.validate(paths: [request.scriptPath])

        lock.lock()
        running = true
        lock.unlock()

        let thread = Thread { [weak self] in self?.run() }
        thread.name = "org.openconnect.Ocelot.vpn"
        // openconnect's TLS and tunnel handling is not shy about stack use.
        thread.stackSize = 1 << 20
        self.thread = thread
        setStage(.launching, detail: "Starting up")
        thread.start()
    }

    /// Asks the main loop to log out and tear down. Safe from any thread.
    public func stop() {
        lock.lock()
        guard running, !cancelling else { lock.unlock(); return }
        cancelling = true
        let waiting = awaitedPromptID != nil
        awaitedPromptID = nil
        lock.unlock()

        setStage(.disconnecting, detail: "Logging out")
        // A form waiting for input is blocking the session thread; release it
        // so the cancel can be processed.
        if waiting { answerSemaphore.signal() }
        send(command: OCELOT_CMD_CANCEL)
    }

    public func pokeStats() {
        send(command: OCELOT_CMD_STATS)
    }

    public func answer(promptID: String, response: String) {
        lock.lock()
        guard awaitedPromptID == promptID else { lock.unlock(); return }
        answerValue = response
        awaitedPromptID = nil
        lock.unlock()
        answerSemaphore.signal()
    }

    private func send(command: ocelot_command) {
        lock.lock()
        let fd = commandFD
        lock.unlock()
        guard fd >= 0 else { return }
        var byte = UInt8(truncatingIfNeeded: command.rawValue)
        _ = withUnsafeBytes(of: &byte) { write(fd, $0.baseAddress, 1) }
    }

    // MARK: - The session thread

    private func run() {
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        guard let vpninfo = ocelot_vpninfo_new("Ocelot (OpenConnect)",
                                               validateCertificateCallback,
                                               processAuthFormCallback,
                                               logCallback,
                                               selfPointer) else {
            finish(reason: "Could not create the openconnect session.")
            return
        }

        lock.lock()
        self.vpninfo = vpninfo
        lock.unlock()

        defer {
            stopStatsTimer()
            lock.lock()
            self.vpninfo = nil
            commandFD = -1
            running = false
            lock.unlock()
            openconnect_vpninfo_free(vpninfo)
        }

        openconnect_set_loglevel(vpninfo, request.verbose ? PRG_TRACE : PRG_INFO)
        openconnect_set_stats_handler(vpninfo, statsCallback)
        openconnect_set_setup_tun_handler(vpninfo, setupTunCallback)

        let fd = openconnect_setup_cmd_pipe(vpninfo)
        lock.lock(); commandFD = fd; lock.unlock()

        if openconnect_set_protocol(vpninfo, request.proto.rawValue) != 0 {
            finish(reason: "Unsupported protocol '\(request.proto.rawValue)'.")
            return
        }
        if openconnect_parse_url(vpninfo, request.server) != 0 {
            finish(reason: "Could not parse the server address '\(request.server)'.")
            return
        }
        // The username is not a connection setting: it is an answer to the
        // login form, filled in by handleAuthForm below.
        if request.tokenMode != .none, let secret = request.tokenSecret, !secret.isEmpty {
            let mode: oc_token_mode_t
            switch request.tokenMode {
            case .totp:     mode = OC_TOKEN_MODE_TOTP
            case .hotp:     mode = OC_TOKEN_MODE_HOTP
            case .yubioath: mode = OC_TOKEN_MODE_YUBIOATH
            case .none:     mode = OC_TOKEN_MODE_NONE
            }
            if openconnect_set_token_mode(vpninfo, mode, secret) != 0 {
                log(level: PRG_ERR, message: "The software token could not be set up.")
            }
        }
        if request.disableDTLS {
            // Asking for no UDP is expressed by never calling setup_dtls.
            log(level: PRG_INFO, message: "UDP transport disabled for this profile.")
        }

        setStage(.authenticating, detail: "Signing in")
        if openconnect_obtain_cookie(vpninfo) != 0 {
            finish(reason: cancelling ? nil : "Authentication failed.")
            return
        }
        if cancelling { finish(reason: nil); return }

        setStage(.negotiating, detail: "Setting up the tunnel")
        if openconnect_make_cstp_connection(vpninfo) != 0 {
            finish(reason: "Could not establish the VPN connection.")
            return
        }

        if !request.disableDTLS {
            if openconnect_setup_dtls(vpninfo, 60) != 0 {
                log(level: PRG_INFO,
                    message: "UDP transport unavailable; continuing over TLS.")
            }
        }

        startStatsTimer()

        // Runs until cancelled or the server drops us. A zero return means the
        // caller asked for a pause, which Ocelot never does.
        while true {
            let result = openconnect_mainloop(vpninfo, 300, 10)
            if result != 0 { break }
        }

        finish(reason: nil)
    }

    private func finish(reason: String?) {
        stopStatsTimer()
        if cancelling && !loggedOut {
            log(level: PRG_ERR,
                message: "The session ended without confirming a logout to the "
                       + "server. It may stay active there until it times out.")
        }
        if let reason {
            emit(.log(LogEntry(date: Date(), level: .error, text: reason)))
        }
        emit(.terminated(code: reason == nil ? 0 : 1, reason: reason))
    }

    // MARK: - Statistics

    private func startStatsTimer() {
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self, isRunning, stage == .connected else { return }
            pokeStats()
        }
        timer.resume()
        statsTimer = timer
    }

    private func stopStatsTimer() {
        statsTimer?.cancel()
        statsTimer = nil
    }

    // MARK: - Callbacks, called on the session thread

    fileprivate func handleLog(level: Int32, message: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        // openconnect announces the logout itself; noticing it is how Ocelot
        // can tell a clean disconnect from a truncated one.
        if text.hasPrefix("Send BYE packet") || text.hasPrefix("Logout successful") {
            lock.lock(); loggedOut = true; lock.unlock()
        }

        let mapped: LogEntry.Level
        switch level {
        case PRG_ERR:   mapped = .error
        case PRG_INFO:  mapped = .info
        default:        mapped = .debug
        }
        emit(.log(LogEntry(date: Date(), level: mapped, text: text)))
    }

    fileprivate func handleStats(_ stats: UnsafePointer<oc_stats>) {
        emit(.stats(ConnStats(rxBytes: stats.pointee.rx_bytes,
                              txBytes: stats.pointee.tx_bytes,
                              rxPackets: stats.pointee.rx_pkts,
                              txPackets: stats.pointee.tx_pkts)))
    }

    /// Called when the tunnel is ready to be configured. Creating the device
    /// here — rather than letting the library do it — is what hands vpnc-script
    /// to openconnect through the public API.
    fileprivate func handleSetupTun() {
        guard let vpninfo else { return }
        if openconnect_setup_tun_device(vpninfo, request.scriptPath, nil) != 0 {
            log(level: PRG_ERR, message: "Could not create the tunnel device.")
            return
        }
        readConnectionInfo()
        setStage(.connected, detail: nil)
    }

    fileprivate func handleCertificate(reason: String) -> Int32 {
        guard let vpninfo else { return 1 }

        // A pin the user already accepted for this profile.
        for pin in request.trustedCerts where !pin.isEmpty {
            if openconnect_check_peer_cert_hash(vpninfo, pin) == 0 { return 0 }
        }

        let pin = openconnect_get_peer_cert_hash(vpninfo).map { String(cString: $0) }
        let details = openconnect_get_peer_cert_details(vpninfo)
        defer { if let details { openconnect_free_cert_info(vpninfo, details) } }

        var context = ["The server's certificate could not be verified: \(reason)"]
        if let details, let text = String(validatingUTF8: details) {
            context.append(contentsOf: text.split(separator: "\n")
                .map(String.init).prefix(4))
        }

        let prompt = PromptRequest(id: UUID().uuidString,
                                   label: "Trust this server's certificate?",
                                   kind: .certTrust,
                                   certPin: pin,
                                   context: context)
        guard let answer = ask(prompt), answer == "yes" else { return 1 }
        return 0
    }

    fileprivate func handleAuthForm(_ form: UnsafeMutablePointer<oc_auth_form>) -> Int32 {
        if cancelling { return Int32(OC_FORM_RESULT_CANCELLED) }

        let plan = AuthFormBridge.plan(form: form) { [weak self] option in
            guard let self else { return nil }
            if option.looksLikeUsername, let user = request.username, !user.isEmpty {
                return user
            }
            if option.isPassword, let password = request.password, !password.isEmpty {
                // Only the first password field: a second one is a second factor
                // and the saved password is not the answer to it.
                lock.lock()
                let alreadyUsed = usedSavedPassword
                usedSavedPassword = true
                lock.unlock()
                return alreadyUsed ? nil : password
            }
            if option.type == Int(OC_FORM_OPT_SELECT),
               let group = request.authgroup, !group.isEmpty {
                return group
            }
            return request.formEntries[option.name]
        }

        // Anything the server said belongs in front of the user, even when no
        // question follows — a rejection often arrives with the next form.
        for line in plan.context {
            emit(.log(LogEntry(date: Date(), level: .info, text: line, source: .server)))
        }

        for question in plan.questions {
            setStage(.authenticating, detail: "Waiting for you")
            guard let answer = ask(question.prompt) else {
                return Int32(OC_FORM_RESULT_CANCELLED)
            }
            AuthFormBridge.apply(answer: answer, to: question, in: form)
        }

        setStage(.authenticating, detail: "Signing in")
        return Int32(OC_FORM_RESULT_OK)
    }

    /// Publishes a question and blocks this thread until it is answered.
    private func ask(_ prompt: PromptRequest) -> String? {
        lock.lock()
        guard !cancelling else { lock.unlock(); return nil }
        awaitedPromptID = prompt.id
        answerValue = nil
        lock.unlock()

        emit(.prompt(prompt))
        answerSemaphore.wait()

        lock.lock()
        let answer = answerValue
        answerValue = nil
        lock.unlock()
        return answer
    }

    // MARK: - Connection details

    private func readConnectionInfo() {
        guard let vpninfo else { return }

        var ipInfo: UnsafePointer<oc_ip_info>?
        guard openconnect_get_ip_info(vpninfo, &ipInfo, nil, nil) == 0,
              let ip = ipInfo?.pointee else { return }

        var updated = ConnInfo()
        updated.ipv4 = ip.addr.map { String(cString: $0) }
        updated.ipv6 = ip.addr6.map { String(cString: $0) }
            ?? ip.netmask6.map { String(cString: $0) }
        updated.interfaceName = openconnect_get_ifname(vpninfo).map { String(cString: $0) }
        updated.cipher = openconnect_get_cstp_cipher(vpninfo).map { String(cString: $0) }

        if let dtls = openconnect_get_dtls_cipher(vpninfo), strlen(dtls) > 0 {
            updated.transport = "DTLS"
        } else {
            updated.transport = "TLS"
        }

        // The DNS servers the *server* pushed, which is what vpnc-script was
        // asked to apply. Comparing this against the system's resolvers is how
        // a silent DNS failure becomes visible.
        var pushed: [String] = []
        withUnsafePointer(to: ip.dns) { tuple in
            tuple.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: 3) { list in
                for index in 0..<3 {
                    if let entry = list[index] { pushed.append(String(cString: entry)) }
                }
            }
        }
        updated.dnsServers = pushed
        if let domain = ip.domain.map({ String(cString: $0) }), !domain.isEmpty {
            updated.searchDomains = domain.split(separator: " ").map(String.init)
        }

        lock.lock()
        info = updated
        lock.unlock()
        emit(.info(updated))
    }

    // MARK: - Helpers

    private func log(level: Int32, message: String) {
        handleLog(level: level, message: message)
    }

    private func setStage(_ newStage: VPNStage, detail: String?) {
        lock.lock()
        if stage == .connected, newStage == .negotiating || newStage == .authenticating {
            lock.unlock()
            return
        }
        let changed = stage != newStage || detail != nil
        stage = newStage
        lock.unlock()
        guard changed else { return }
        emit(.stage(newStage, detail: detail))
    }
}

// MARK: - C callback trampolines

private func engine(from privdata: UnsafeMutableRawPointer?) -> OpenConnectEngine? {
    guard let privdata else { return nil }
    return Unmanaged<OpenConnectEngine>.fromOpaque(privdata).takeUnretainedValue()
}

private let logCallback: ocelot_log_fn = { privdata, level, message in
    guard let message else { return }
    engine(from: privdata)?.handleLog(level: level, message: String(cString: message))
}

private let statsCallback: openconnect_stats_vfn = { privdata, stats in
    guard let stats else { return }
    engine(from: privdata)?.handleStats(stats)
}

private let setupTunCallback: openconnect_setup_tun_vfn = { privdata in
    engine(from: privdata)?.handleSetupTun()
}

private let validateCertificateCallback: openconnect_validate_peer_cert_vfn = { privdata, reason in
    guard let engine = engine(from: privdata) else { return 1 }
    return engine.handleCertificate(reason: reason.map { String(cString: $0) } ?? "unknown")
}

private let processAuthFormCallback: openconnect_process_auth_form_vfn = { privdata, form in
    guard let engine = engine(from: privdata), let form else {
        return Int32(OC_FORM_RESULT_ERR)
    }
    return engine.handleAuthForm(form)
}
