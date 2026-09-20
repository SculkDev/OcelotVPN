import Foundation

/// Implemented by the privileged helper, called by the app.
///
/// Only primitives and `Data` cross the boundary: structured payloads are JSON
/// so we never have to teach `NSSecureCoding` about our model types.
@objc public protocol HelperProtocol {
    /// Version of the *installed* helper, used to detect a stale install.
    func helperVersion(reply: @escaping (String) -> Void)

    /// `requestData` is a JSON-encoded ``ConnectRequest``.
    /// The reply carries `nil` on success or a human-readable failure message.
    func connect(requestData: Data, reply: @escaping (String?) -> Void)

    func disconnect(reply: @escaping (Bool) -> Void)

    /// Answer a ``PromptRequest`` previously delivered to the client.
    func answerPrompt(id: String, response: String)

    /// Ask openconnect to emit a fresh stats line (SIGUSR1).
    func pokeStats()

    /// Stop any session and exit the daemon. launchd starts it again on the
    /// next connection, which is also how a rebuilt helper takes over — it
    /// otherwise stays resident for as long as the app holds a connection.
    /// The app follows up with `SMAppService` when actually uninstalling.
    func uninstall(reply: @escaping (Bool) -> Void)
}

/// Implemented by the app, called by the helper.
@objc public protocol HelperClientProtocol {
    /// `eventData` is a JSON-encoded ``HelperEvent``.
    func receiveEvent(_ eventData: Data)
}
