import Foundation
import OcelotKit

/// Tells the user when a newer Ocelot exists.
///
/// Deliberately not an auto-updater: Ocelot installs a privileged helper, and
/// silently replacing the binary behind that is a bigger promise than a VPN
/// client needs to make. This checks a small JSON manifest, and the user
/// downloads deliberately. The manifest can sit on a company site or point at a
/// GitHub release asset — the app does not care which.
@MainActor
final class UpdateChecker: ObservableObject {
    typealias Release = UpdateManifest

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        /// Nothing has been published yet. Not an error: it is the normal state
        /// of a build made before its own release exists.
        case noReleasesYet
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastChecked: Date?

    /// Set at build time; absent in development builds.
    private var feedURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "OcelotUpdateFeedURL") as? String)
            .flatMap { $0.hasPrefix("http") ? URL(string: $0) : nil }
    }

    var isConfigured: Bool { feedURL != nil }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "0"
    }

    func check(force: Bool = false) async {
        guard let feedURL else {
            state = .failed("This build has no update feed configured.")
            return
        }
        // Once a day is plenty for a VPN client.
        if !force, let lastChecked,
           Date().timeIntervalSince(lastChecked) < 24 * 60 * 60 {
            return
        }

        state = .checking
        do {
            var request = URLRequest(url: feedURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 {
                // No release carries a manifest yet — expected before the first
                // one is published, and not worth alarming anybody about.
                lastChecked = Date()
                state = .noReleasesYet
                return
            }
            guard status == 200 else {
                throw URLError(.badServerResponse)
            }
            let release = try JSONDecoder().decode(UpdateManifest.self, from: data)
            lastChecked = Date()

            let system = ProcessInfo.processInfo.operatingSystemVersion
            if release.isNewer(than: currentVersion), release.canRunOn(system) {
                state = .available(release)
            } else if release.isNewer(than: currentVersion) {
                // Offering a download that cannot launch is worse than silence.
                state = .failed("Ocelot \(release.version) needs macOS "
                              + "\(release.minimumSystemVersion ?? "newer") or later.")
            } else {
                state = .upToDate
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

}
