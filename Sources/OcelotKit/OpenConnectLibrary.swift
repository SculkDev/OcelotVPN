import COpenConnect
import Foundation

/// Facts about the libopenconnect the app is linked against.
///
/// Ocelot used to answer this by running `openconnect --version` as a
/// subprocess; now that the library is linked in, it can simply be asked.
public enum OpenConnectLibrary {
    /// e.g. `v9.21-25-g70d1e79d`
    public static var version: String {
        openconnect_get_version().map { String(cString: $0) } ?? "unknown"
    }

    /// Protocol identifiers this build actually supports, straight from the
    /// library rather than a list hard-coded in the UI.
    public static var supportedProtocols: [String] {
        var list: UnsafeMutablePointer<oc_vpn_proto>?
        let count = openconnect_get_supported_protocols(&list)
        guard count > 0, let list else { return [] }
        defer { openconnect_free_supported_protocols(list) }
        return (0..<Int(count)).compactMap { list[$0].name.map { String(cString: $0) } }
    }
}
