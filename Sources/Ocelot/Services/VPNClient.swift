import Foundation
import OcelotKit

/// App-side end of the XPC link to the privileged helper.
///
/// The connection is lazy: it comes up on first use and is re-established after
/// the helper's idle exit, which is normal and not an error.
final class VPNClient: NSObject, HelperClientProtocol {
    /// Delivered on the main queue.
    var onEvent: ((HelperEvent) -> Void)?
    var onConnectionProblem: ((String) -> Void)?

    private var connection: NSXPCConnection?
    private let lock = NSLock()

    // MARK: - Connection

    private func proxy() -> HelperProtocol? {
        lock.lock()
        defer { lock.unlock() }

        if connection == nil {
            let newConnection = NSXPCConnection(machServiceName: OcelotIDs.machServiceName,
                                                options: .privileged)
            newConnection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
            newConnection.exportedInterface = NSXPCInterface(with: HelperClientProtocol.self)
            newConnection.exportedObject = self

            let drop: () -> Void = { [weak self] in
                guard let self else { return }
                lock.lock()
                connection = nil
                lock.unlock()
            }
            newConnection.invalidationHandler = drop
            newConnection.interruptionHandler = drop

            newConnection.resume()
            connection = newConnection
        }

        let remote = connection?.remoteObjectProxyWithErrorHandler { [weak self] error in
            DispatchQueue.main.async {
                self?.onConnectionProblem?(error.localizedDescription)
            }
        }
        return remote as? HelperProtocol
    }

    func invalidate() {
        lock.lock()
        connection?.invalidate()
        connection = nil
        lock.unlock()
    }

    // MARK: - Commands

    func fetchHelperVersion(_ completion: @escaping (String?) -> Void) {
        guard let proxy = proxy() else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var answered = false
        proxy.helperVersion { version in
            answered = true
            DispatchQueue.main.async { completion(version) }
        }
        // If the helper is not installed the reply never arrives, only the error
        // handler fires, so time the request out ourselves.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if !answered { completion(nil) }
        }
    }

    func connect(_ request: ConnectRequest, completion: @escaping (String?) -> Void) {
        guard let proxy = proxy(), let data = try? JSONEncoder().encode(request) else {
            DispatchQueue.main.async { completion("Could not reach the privileged helper.") }
            return
        }
        proxy.connect(requestData: data) { failure in
            DispatchQueue.main.async { completion(failure) }
        }
    }

    func disconnect() {
        proxy()?.disconnect { _ in }
    }

    func answer(promptID: String, response: String) {
        proxy()?.answerPrompt(id: promptID, response: response)
    }

    func pokeStats() {
        proxy()?.pokeStats()
    }

    /// Asks the helper to exit so launchd starts the current build next time.
    /// Unlike ``uninstallHelper(_:)`` this leaves the registration in place.
    func restartHelper(_ completion: @escaping () -> Void) {
        guard let proxy = proxy() else { completion(); return }
        proxy.uninstall { _ in
            DispatchQueue.main.async { [weak self] in
                self?.invalidate()
                completion()
            }
        }
    }

    func uninstallHelper(_ completion: @escaping () -> Void) {
        guard let proxy = proxy() else { completion(); return }
        proxy.uninstall { _ in
            DispatchQueue.main.async { completion() }
        }
    }

    // MARK: - HelperClientProtocol

    func receiveEvent(_ eventData: Data) {
        guard let event = HelperEvent.decode(eventData) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?(event)
        }
    }
}
