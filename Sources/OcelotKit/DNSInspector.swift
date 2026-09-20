import Foundation
import SystemConfiguration

/// Reads back the DNS configuration macOS actually ended up with for a tunnel.
///
/// openconnect hands the servers it was given to vpnc-script and never logs
/// them, so if the script fails to apply them the tunnel comes up looking
/// healthy while no name on the VPN resolves. Checking the dynamic store
/// afterwards is the only way to notice.
public enum DNSInspector {
    public struct Result: Sendable, Equatable {
        public var servers: [String]
        public var searchDomains: [String]
        /// True when the resolver applies to every lookup rather than only to
        /// the VPN's own search domains.
        public var isPrimary: Bool

        public init(servers: [String] = [], searchDomains: [String] = [],
                    isPrimary: Bool = false) {
            self.servers = servers
            self.searchDomains = searchDomains
            self.isPrimary = isPrimary
        }

        public var isEmpty: Bool { servers.isEmpty }
    }

    /// vpnc-script writes `State:/Network/Service/<tundev>/DNS`, keyed by the
    /// interface name rather than a service UUID.
    public static func configuration(forInterface interface: String) -> Result {
        guard let store = SCDynamicStoreCreate(nil, "org.openconnect.Ocelot" as CFString,
                                               nil, nil) else {
            return Result()
        }

        var result = Result()
        let key = "State:/Network/Service/\(interface)/DNS" as CFString
        if let dict = SCDynamicStoreCopyValue(store, key) as? [String: Any] {
            result.servers = dict["ServerAddresses"] as? [String] ?? []
            result.searchDomains = dict["SearchDomains"] as? [String] ?? []
        }

        // Whether those servers are consulted for everything depends on the
        // global resolver, which configd recomputes from all the services.
        if let global = SCDynamicStoreCopyValue(
                store, "State:/Network/Global/DNS" as CFString) as? [String: Any],
           let globalServers = global["ServerAddresses"] as? [String] {
            result.isPrimary = !result.servers.isEmpty
                && result.servers.contains { globalServers.contains($0) }
        }
        return result
    }
}
