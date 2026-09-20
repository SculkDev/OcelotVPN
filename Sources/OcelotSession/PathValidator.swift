import Foundation
import Security

/// The helper runs as root and executes paths the app hands it, so those paths
/// have to be trustworthy. Rather than guessing from file ownership — the usual
/// `/Applications` is group-writable by `admin`, so ownership proves little — we
/// require the executables to live inside an app bundle whose code signature
/// satisfies the same requirement we demand of our XPC clients.
public enum PathValidator {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    /// Set `OCELOT_ALLOW_UNSAFE_PATHS=1` in the launchd plist to skip signature
    /// checking. Only for running straight out of a build directory.
    static var allowsUnsafePaths: Bool {
        ProcessInfo.processInfo.environment["OCELOT_ALLOW_UNSAFE_PATHS"] == "1"
    }

    private static var clientRequirement: String? {
        ProcessInfo.processInfo.environment["OCELOT_CLIENT_REQUIREMENT"]
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Checks that every path exists, is executable, and is sealed inside one
    /// validly signed app bundle.
    public static func validate(paths: [String]) throws {
        for path in paths { try checkFile(path) }
        guard !allowsUnsafePaths else { return }

        guard let requirement = clientRequirement else {
            throw Failure(description: "No client requirement configured; refusing to run.")
        }

        let bundles = try paths.map { try enclosingAppBundle(of: $0) }
        guard Set(bundles).count == 1, let bundle = bundles.first else {
            throw Failure(description:
                "openconnect and vpnc-script must come from the same app bundle.")
        }
        try checkSignature(of: bundle, against: requirement)
    }

    private static func checkFile(_ path: String) throws {
        guard path.hasPrefix("/") else {
            throw Failure(description: "Path must be absolute: \(path)")
        }
        guard path == (path as NSString).standardizingPath else {
            throw Failure(description: "Path must be canonical: \(path)")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw Failure(description: "Not found: \(path)")
        }
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw Failure(description: "Not executable: \(path)")
        }
    }

    /// Walks up from a file to the `.app` directory containing it.
    private static func enclosingAppBundle(of path: String) throws -> String {
        var current = (path as NSString).deletingLastPathComponent
        while current != "/" && !current.isEmpty {
            if current.hasSuffix(".app") { return current }
            current = (current as NSString).deletingLastPathComponent
        }
        throw Failure(description:
            "\(path) is not inside an app bundle. Install Ocelot in /Applications, "
            + "or set OCELOT_ALLOW_UNSAFE_PATHS=1 for development.")
    }

    private static func checkSignature(of bundlePath: String,
                                      against requirement: String) throws {
        var staticCode: SecStaticCode?
        let url = URL(fileURLWithPath: bundlePath) as CFURL
        guard SecStaticCodeCreateWithPath(url, [], &staticCode) == errSecSuccess,
              let code = staticCode else {
            throw Failure(description: "Could not read the signature of \(bundlePath).")
        }

        var secRequirement: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [],
                                             &secRequirement) == errSecSuccess,
              let expected = secRequirement else {
            throw Failure(description: "The configured client requirement is malformed.")
        }

        // Nested + strict validation also covers the sealed resources, which is
        // what protects vpnc-script from being swapped out.
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures
                               | kSecCSCheckNestedCode
                               | kSecCSStrictValidate)
        var error: Unmanaged<CFError>?
        let status = SecStaticCodeCheckValidityWithErrors(code, flags, expected, &error)
        guard status == errSecSuccess else {
            let detail = error?.takeRetainedValue().localizedDescription
                ?? "status \(status)"
            throw Failure(description:
                "\(bundlePath) failed signature validation (\(detail)). The app and "
                + "its helper must be signed with the same identity.")
        }
    }
}
