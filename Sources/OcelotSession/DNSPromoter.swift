import Foundation
import OcelotKit

/// Widens a split-DNS tunnel to cover every lookup.
///
/// When the server pushes a default domain, vpnc-script registers the VPN's
/// resolver with `SupplementalMatchDomains`, so macOS consults it *only* for
/// that domain. Anything in another internal zone falls through to the normal
/// resolver and fails to resolve. Dropping the match domains leaves the entry
/// as the service's plain resolver, which — combined with the `OverridePrimary`
/// flag vpnc-script already sets on the tunnel's IPv4 dictionary — makes it the
/// default for everything.
///
/// The edit is made with `scutil` rather than `SCDynamicStoreSetValue` so it
/// outlives this process, exactly as vpnc-script's own writes do. vpnc-script
/// removes the whole key on disconnect, so there is nothing to undo.
enum DNSPromoter {
    struct Outcome {
        var changed: Bool
        var message: String
    }

    static func promote(interface: String) -> Outcome {
        let key = "State:/Network/Service/\(interface)/DNS"
        let script = """
        open
        get \(key)
        d.remove SupplementalMatchDomains
        d.remove SupplementalMatchOrders
        d.remove DomainName
        set \(key)
        close
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output

        do {
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
            try input.fileHandleForWriting.close()
            process.waitUntilExit()
        } catch {
            return Outcome(changed: false,
                           message: "Could not run scutil: \(error.localizedDescription)")
        }

        guard process.terminationStatus == 0 else {
            return Outcome(changed: false,
                           message: "scutil exited with status \(process.terminationStatus)")
        }

        // Confirm rather than assume: scutil reports success even when the key
        // it was asked to edit did not exist.
        let after = DNSInspector.configuration(forInterface: interface)
        if after.servers.isEmpty {
            return Outcome(changed: false,
                           message: "No resolver is registered for \(interface).")
        }
        return Outcome(changed: true,
                       message: "DNS for \(interface) now handles all lookups: "
                              + after.servers.joined(separator: ", "))
    }
}
