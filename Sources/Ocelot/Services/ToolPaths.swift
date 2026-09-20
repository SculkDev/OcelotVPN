import Foundation
import OcelotKit

/// Locates vpnc-script, the one external file a session still needs.
///
/// openconnect itself is linked into the helper, so there is no binary to find
/// any more. In a released build the script ships inside the app bundle; during
/// development it may only exist in the build directory.
enum ToolPaths {
    /// vpnc-script is a shell script, so it ships as a sealed resource rather
    /// than as nested code.
    static let bundledDirectories = ["Contents/Resources", "Contents/Helpers"]

    static var vpncScript: String? {
        candidates(for: "vpnc-script").first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func candidates(for name: String) -> [String] {
        var paths: [String] = []
        if let override = ProcessInfo.processInfo
            .environment["OCELOT_\(name.uppercased().replacingOccurrences(of: "-", with: "_"))"] {
            paths.append(override)
        }
        for directory in bundledDirectories {
            paths.append(Bundle.main.bundleURL
                .appendingPathComponent(directory)
                .appendingPathComponent(name).path)
        }
        // Running straight out of `swift build`, where the executable sits in
        // .build/out/Products/<config>/ and `make` has staged the script three
        // levels up. Derived from the binary's own location rather than a
        // hard-coded home directory, so it works for any checkout.
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
        for depth in 1...4 {
            var candidate = executable
            for _ in 0..<depth { candidate.deleteLastPathComponent() }
            paths.append(candidate.appendingPathComponent(name).path)
        }

        // Finally, a system-wide install.
        paths.append("/opt/homebrew/etc/vpnc/\(name)")
        paths.append("/usr/local/etc/vpnc/\(name)")
        paths.append("/etc/vpnc/\(name)")
        return paths
    }

    /// Human-readable summary for the settings screen.
    static var summary: (openconnect: String, script: String) {
        ("linked in (\(OpenConnectLibrary.version))", vpncScript ?? "not found")
    }
}
