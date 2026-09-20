import OcelotKit
import XCTest

/// The app and helper ship together but launchd can keep an older helper alive,
/// so the JSON they exchange has to survive a version skew.
final class WireCompatibilityTests: XCTestCase {
    func testConnInfoDecodesWithoutTheDNSFields() throws {
        let old = #"{"ipv4":"10.0.0.5","interfaceName":"utun4","transport":"DTLS"}"#
        let info = try JSONDecoder().decode(ConnInfo.self, from: Data(old.utf8))
        XCTAssertEqual(info.ipv4, "10.0.0.5")
        XCTAssertEqual(info.dnsServers, [])
        XCTAssertFalse(info.dnsChecked)
    }

    func testPromptDecodesWithoutContext() throws {
        let old = #"{"id":"1","label":"Password:","kind":"secret","choices":[]}"#
        let prompt = try JSONDecoder().decode(PromptRequest.self, from: Data(old.utf8))
        XCTAssertEqual(prompt.kind, .secret)
        XCTAssertEqual(prompt.context, [])
    }

    func testLogEntryDecodesWithoutSource() throws {
        let old = #"{"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","date":0,"level":"info","text":"hi"}"#
        let entry = try JSONDecoder().decode(LogEntry.self, from: Data(old.utf8))
        XCTAssertEqual(entry.text, "hi")
        XCTAssertEqual(entry.source, .openconnect)
    }

    func testRoundTripKeepsNewFields() throws {
        var info = ConnInfo()
        info.dnsServers = ["10.0.0.53"]
        info.dnsChecked = true
        let data = try JSONEncoder().encode(info)
        let back = try JSONDecoder().decode(ConnInfo.self, from: data)
        XCTAssertEqual(back, info)
    }
}

/// Saved profiles and in-flight requests are decoded by code that may be older
/// or newer than the writer; losing either would be worse than a wrong default.
final class ConnectRequestCompatibilityTests: XCTestCase {
    func testConnectRequestDecodesWithoutDNSMode() throws {
        // Note the stale `openconnectPath`: helpers before 2.0.0 required it.
        // Unknown keys must be ignored rather than rejected.
        let old = """
        {"server":"vpn.example.com","proto":"anyconnect","trustedCerts":[],
         "tokenMode":"none","formEntries":{},"extraArguments":[],
         "disableDTLS":false,"verbose":false,
         "openconnectPath":"/a","scriptPath":"/b"}
        """
        let request = try JSONDecoder().decode(ConnectRequest.self, from: Data(old.utf8))
        XCTAssertEqual(request.dnsMode, .automatic)
        XCTAssertEqual(request.server, "vpn.example.com")
    }

    func testUnknownFutureKeysAreIgnored() throws {
        let future = """
        {"server":"vpn.example.com","scriptPath":"/b",
         "somethingFromNextVersion":42}
        """
        let request = try JSONDecoder().decode(ConnectRequest.self, from: Data(future.utf8))
        XCTAssertEqual(request.proto, .anyconnect)
    }
}

/// Profiles live in a JSON file that survives app updates. A decoder that
/// rejects an older file would silently empty the user's profile list, so this
/// is the test that matters most for their data.
final class ProfileCompatibilityTests: XCTestCase {
    func testDecodesAProfileWrittenBeforeDNSModeExisted() throws {
        let old = """
        [{"id":"11111111-1111-1111-1111-111111111111","name":"Work VPN",
          "server":"vpn.corp.example.com","proto":"anyconnect","username":"eduard",
          "authgroup":"","tokenMode":"totp","hasSavedPassword":true,
          "hasSavedTokenSecret":false,"trustedCerts":["pin-sha256:abc="],
          "disableDTLS":false,"extraArguments":[],"emoji":"🏢",
          "connectAtLaunch":false}]
        """
        let profiles = try JSONDecoder().decode([Profile].self, from: Data(old.utf8))
        XCTAssertEqual(profiles.count, 1, "an older profile file must not be discarded")
        XCTAssertEqual(profiles[0].name, "Work VPN")
        XCTAssertEqual(profiles[0].trustedCerts, ["pin-sha256:abc="])
        XCTAssertEqual(profiles[0].dnsMode, .automatic, "new field falls back")
    }

    func testDecodesAMinimalProfile() throws {
        let minimal = #"[{"server":"vpn.example.com"}]"#
        let profiles = try JSONDecoder().decode([Profile].self, from: Data(minimal.utf8))
        XCTAssertEqual(profiles.count, 1)
        XCTAssertEqual(profiles[0].emoji, "🐾")
        XCTAssertEqual(profiles[0].proto, .anyconnect)
        XCTAssertTrue(profiles[0].isUsable)
    }

    func testRoundTrip() throws {
        let profile = Profile(name: "Lab", server: "lab.example.net",
                              proto: .fortinet, dnsMode: .allQueries)
        let data = try JSONEncoder().encode(profile)
        let back = try JSONDecoder().decode(Profile.self, from: data)
        XCTAssertEqual(back, profile)
    }
}

/// The filled area under the throughput line. A wedge bug here is invisible
/// with smooth test data and glaring with real traffic, so these cases use the
/// shape real traffic has: mostly idle, with bursts.
final class SparklineGeometryTests: XCTestCase {
    private let size = CGSize(width: 100, height: 40)

    /// The case that was drawn wrong: a spike in the first sample used to fill
    /// a wedge from there to the bottom-right corner, covering the whole chart.
    func testLeadingSpikeDoesNotFillTheWholeChart() {
        var samples = [Double](repeating: 0, count: 20)
        samples[0] = 1_000_000

        let path = SparklineGeometry.fillPath(samples: samples, size: size)

        // Well to the right and high up: idle, so it must be outside the fill.
        XCTAssertFalse(path.contains(CGPoint(x: 80, y: 10)),
                       "idle samples must not be covered by the leading spike")
        // Just under the spike: inside.
        XCTAssertTrue(path.contains(CGPoint(x: 1, y: 38)),
                      "the area beneath the first sample should be filled")
    }

    func testFillIsClosedToTheBaseline() {
        let samples: [Double] = [0, 500, 0, 500, 0]
        let path = SparklineGeometry.fillPath(samples: samples, size: size)

        // Directly below a peak is filled; directly above it is not.
        XCTAssertTrue(path.contains(CGPoint(x: 25, y: 39)))
        XCTAssertFalse(path.contains(CGPoint(x: 25, y: 1)))
        // The trough between two peaks is empty above the baseline.
        XCTAssertFalse(path.contains(CGPoint(x: 50, y: 20)))
    }

    func testPeakIsScaledToFitAndBaselineSitsAtTheBottom() {
        let points = SparklineGeometry.points(samples: [0, 100], size: size)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points[0].y, size.height, accuracy: 0.01,
                       "a zero sample sits on the baseline")
        XCTAssertEqual(points[1].y, size.height * 0.08, accuracy: 0.01,
                       "the peak keeps a little headroom")
    }

    func testAllZeroSamplesStayFlatOnTheBaseline() {
        let points = SparklineGeometry.points(samples: [Double](repeating: 0, count: 5),
                                              size: size)
        XCTAssertTrue(points.allSatisfy { abs($0.y - size.height) < 0.01 },
                      "an idle tunnel must not scale noise up to full height")
    }

    func testDegenerateInputsProduceEmptyPaths() {
        XCTAssertTrue(SparklineGeometry.points(samples: [1], size: size).isEmpty)
        XCTAssertTrue(SparklineGeometry.fillPath(samples: [], size: size).isEmpty)
        XCTAssertTrue(SparklineGeometry.points(samples: [1, 2],
                                               size: .zero).isEmpty)
    }
}

/// Update checking hinges on this, and both ways of getting it wrong are quiet:
/// nagging forever, or never mentioning a release.
final class VersionNumberTests: XCTestCase {
    func testDoubleDigitsBeatSingleDigits() {
        XCTAssertTrue(VersionNumber.isNewer("1.10.0", than: "1.9.0"),
                      "a string comparison gets this backwards")
        XCTAssertFalse(VersionNumber.isNewer("1.9.0", than: "1.10.0"))
    }

    func testEqualVersionsAreNotNewer() {
        XCTAssertFalse(VersionNumber.isNewer("2.0.0", than: "2.0.0"))
    }

    func testMissingComponentsCountAsZero() {
        XCTAssertFalse(VersionNumber.isNewer("1.0", than: "1.0.0"))
        XCTAssertTrue(VersionNumber.isNewer("1.0.1", than: "1.0"))
    }

    func testPrereleaseSuffixesDoNotBreakComparison() {
        XCTAssertTrue(VersionNumber.isNewer("1.2.0-beta3", than: "1.1.9"))
    }

    func testOrdering() {
        let sorted = ["1.9.0", "1.10.0", "1.2.0", "2.0.0"]
            .sorted { VersionNumber.compare($0, $1) < 0 }
        XCTAssertEqual(sorted, ["1.2.0", "1.9.0", "1.10.0", "2.0.0"])
    }
}

/// The update manifest is written by `make dist` and read by the app. If the
/// two drift apart nothing breaks loudly — updates just stop being offered, and
/// nobody finds out until they wonder why users are on old builds.
final class UpdateManifestTests: XCTestCase {
    /// Byte-for-byte the shape `make dist` emits.
    private let generated = """
    {
      "version": "1.0.0",
      "build": "70d1e79d",
      "minimumSystemVersion": "26.0",
      "url": "https://github.com/mraliscoder/OcelotVPN/releases/download/v1.0.0/Ocelot-1.0.0.dmg",
      "sha256": "e3244cdac39a2a0c9f93de3f44f05fa49d4c981c4ce0bf1893619bbbe31019d2",
      "notes": "https://github.com/mraliscoder/OcelotVPN/releases/tag/v1.0.0"
    }
    """

    func testDecodesWhatTheBuildGenerates() throws {
        let manifest = try JSONDecoder().decode(UpdateManifest.self,
                                                from: Data(generated.utf8))
        XCTAssertEqual(manifest.version, "1.0.0")
        XCTAssertTrue(manifest.url.hasSuffix("Ocelot-1.0.0.dmg"))
        XCTAssertEqual(manifest.minimumSystemVersion, "26.0")
        XCTAssertEqual(manifest.sha256?.count, 64)
    }

    func testOffersOnlyNewerVersions() throws {
        let manifest = try JSONDecoder().decode(UpdateManifest.self,
                                                from: Data(generated.utf8))
        XCTAssertTrue(manifest.isNewer(than: "0.9.0"))
        XCTAssertFalse(manifest.isNewer(than: "1.0.0"))
        XCTAssertFalse(manifest.isNewer(than: "1.0.1"))
    }

    /// Offering a download that refuses to launch is worse than saying nothing.
    func testRespectsTheMinimumSystemVersion() throws {
        let manifest = try JSONDecoder().decode(UpdateManifest.self,
                                                from: Data(generated.utf8))
        XCTAssertTrue(manifest.canRunOn(
            OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)))
        XCTAssertTrue(manifest.canRunOn(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 1, patchVersion: 0)))
        XCTAssertFalse(manifest.canRunOn(
            OperatingSystemVersion(majorVersion: 15, minorVersion: 6, patchVersion: 0)))
    }

    func testAManifestWithoutAMinimumIsAlwaysOffered() {
        let manifest = UpdateManifest(version: "2.0.0", url: "https://example.com/x.dmg")
        XCTAssertTrue(manifest.canRunOn(
            OperatingSystemVersion(majorVersion: 13, minorVersion: 0, patchVersion: 0)))
    }

    func testOptionalFieldsMayBeAbsent() throws {
        let minimal = #"{"version":"1.2.3","url":"https://example.com/a.dmg"}"#
        let manifest = try JSONDecoder().decode(UpdateManifest.self,
                                                from: Data(minimal.utf8))
        XCTAssertNil(manifest.sha256)
        XCTAssertNil(manifest.minimumSystemVersion)
    }
}
