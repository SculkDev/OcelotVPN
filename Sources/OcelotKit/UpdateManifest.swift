import Foundation

/// The small JSON document a released build publishes so installed copies can
/// notice a newer one.
///
/// It lives here rather than beside the checker so the shape is pinned by a
/// test against what `make dist` actually writes. If the generator and the
/// parser ever disagree, updates simply stop appearing — a failure nobody
/// notices until someone asks why nobody upgraded.
public struct UpdateManifest: Codable, Equatable, Sendable {
    public var version: String
    public var url: String
    public var build: String?
    public var sha256: String?
    public var notes: String?
    public var minimumSystemVersion: String?

    public init(version: String, url: String, build: String? = nil,
                sha256: String? = nil, notes: String? = nil,
                minimumSystemVersion: String? = nil) {
        self.version = version
        self.url = url
        self.build = build
        self.sha256 = sha256
        self.notes = notes
        self.minimumSystemVersion = minimumSystemVersion
    }

    /// Whether this release is newer than the version given.
    public func isNewer(than current: String) -> Bool {
        VersionNumber.isNewer(version, than: current)
    }

    /// Whether the running system can actually install it, so the app does not
    /// offer a download that will refuse to launch.
    public func canRunOn(_ systemVersion: OperatingSystemVersion) -> Bool {
        guard let minimum = minimumSystemVersion else { return true }
        let running = "\(systemVersion.majorVersion).\(systemVersion.minorVersion)"
        return VersionNumber.compare(running, minimum) >= 0
    }
}
