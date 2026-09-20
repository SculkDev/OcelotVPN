import Foundation
import OcelotKit
import OcelotSession

/// The root-side implementation of ``HelperProtocol``.
///
/// One connection at a time owns the VPN session. Events are broadcast to every
/// connected client so the menu bar and the main window stay in step even if
/// the app reconnects to the helper.
final class HelperService: NSObject, NSXPCListenerDelegate, HelperProtocol {
    private let listener: NSXPCListener
    private let lock = NSLock()
    private var clients: [NSXPCConnection] = []
    private var session: OpenConnectEngine?
    private var lastStage: VPNStage = .idle
    private var lastInfo = ConnInfo()

    /// Shuts the daemon down once nobody has needed it for a while, so we are
    /// not a permanently resident root process.
    private var idleTimer: DispatchSourceTimer?
    private let idleQueue = DispatchQueue(label: "org.openconnect.Ocelot.idle")

    override init() {
        listener = NSXPCListener(machServiceName: OcelotIDs.machServiceName)
        super.init()
        listener.delegate = self
    }

    func run() {
        listener.resume()
        log("helper \(OcelotIDs.helperVersion) listening on \(OcelotIDs.machServiceName)")
        scheduleIdleCheck()
        RunLoop.main.run()
    }

    // MARK: - NSXPCListenerDelegate

    func listener(_ listener: NSXPCListener,
                  shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // Anyone who can reach this Mach service is asking a root process to
        // run a binary, so only our own signed app may connect.
        if let requirement = ProcessInfo.processInfo.environment["OCELOT_CLIENT_REQUIREMENT"],
           !requirement.isEmpty {
            connection.setCodeSigningRequirement(requirement)
        } else {
            log("refusing connection: OCELOT_CLIENT_REQUIREMENT is not set")
            return false
        }

        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = self
        connection.remoteObjectInterface = NSXPCInterface(with: HelperClientProtocol.self)

        connection.invalidationHandler = { [weak self] in self?.remove(connection) }
        connection.interruptionHandler = { [weak self] in self?.remove(connection) }

        lock.lock()
        clients.append(connection)
        lock.unlock()

        connection.resume()
        log("client connected (\(clients.count) total)")

        // Bring a freshly attached client up to date.
        send(.stage(lastStage, detail: nil), to: connection)
        if lastStage == .connected { send(.info(lastInfo), to: connection) }
        return true
    }

    private func remove(_ connection: NSXPCConnection) {
        lock.lock()
        clients.removeAll { $0 === connection }
        let remaining = clients.count
        lock.unlock()
        log("client disconnected (\(remaining) remaining)")
    }

    // MARK: - HelperProtocol

    func helperVersion(reply: @escaping (String) -> Void) {
        reply(OcelotIDs.helperVersion)
    }

    func connect(requestData: Data, reply: @escaping (String?) -> Void) {
        guard let request = try? JSONDecoder().decode(ConnectRequest.self, from: requestData) else {
            reply("The connection request could not be decoded.")
            return
        }
        if let existing = session, existing.isRunning {
            reply("A VPN session is already running.")
            return
        }

        let newSession = OpenConnectEngine(request: request) { [weak self] event in
            self?.handle(event: event)
        }
        session = newSession
        lastStage = .launching
        lastInfo = ConnInfo()

        do {
            try newSession.start()
            reply(nil)
        } catch {
            session = nil
            lastStage = .failed
            let message = (error as? PathValidator.Failure)?.description
                ?? error.localizedDescription
            broadcast(.stage(.failed, detail: message))
            reply(message)
        }
    }

    func disconnect(reply: @escaping (Bool) -> Void) {
        guard let session, session.isRunning else {
            lastStage = .idle
            broadcast(.stage(.idle, detail: nil))
            reply(false)
            return
        }
        session.stop()
        reply(true)
    }

    func answerPrompt(id: String, response: String) {
        session?.answer(promptID: id, response: response)
    }

    func pokeStats() {
        session?.pokeStats()
    }

    func uninstall(reply: @escaping (Bool) -> Void) {
        session?.stop()
        reply(true)
        // Give the reply time to make it back across the connection.
        idleQueue.asyncAfter(deadline: .now() + 1) { exit(0) }
    }

    // MARK: - Event fan-out

    private func handle(event: HelperEvent) {
        switch event {
        case .stage(let stage, _):
            lastStage = stage
        case .info(let info):
            lastInfo = info
        case .terminated:
            lastStage = .idle
            lastInfo = ConnInfo()
            session = nil
            broadcast(event)
            broadcast(.stage(.idle, detail: nil))
            return
        default:
            break
        }
        broadcast(event)
    }

    private func broadcast(_ event: HelperEvent) {
        lock.lock()
        let targets = clients
        lock.unlock()
        for connection in targets { send(event, to: connection) }
    }

    private func send(_ event: HelperEvent, to connection: NSXPCConnection) {
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
            // The client went away mid-send; invalidation cleans up after us.
        }
        (proxy as? HelperClientProtocol)?.receiveEvent(event.encoded())
    }

    // MARK: - Idle exit

    private func scheduleIdleCheck() {
        let timer = DispatchSource.makeTimerSource(queue: idleQueue)
        timer.schedule(deadline: .now() + 60, repeating: 60)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            lock.lock()
            let hasClients = !clients.isEmpty
            lock.unlock()
            let running = session?.isRunning ?? false
            if !hasClients && !running {
                log("idle with no clients; exiting")
                exit(0)
            }
        }
        timer.resume()
        idleTimer = timer
    }
}

/// Goes to the unified log, readable with
/// `log stream --predicate 'process == "OcelotHelper"'`.
func log(_ message: String) {
    FileHandle.standardError.write(Data(("[OcelotHelper] " + message + "\n").utf8))
}
