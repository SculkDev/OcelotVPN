import Foundation

// MARK: - Connection request

public enum VPNProtocol: String, Codable, CaseIterable, Sendable {
    case anyconnect, nc, gp, pulse, f5, fortinet, array

    public var displayName: String {
        switch self {
        case .anyconnect: return "Cisco AnyConnect"
        case .nc:         return "Juniper Network Connect"
        case .gp:         return "Palo Alto GlobalProtect"
        case .pulse:      return "Pulse Connect Secure"
        case .f5:         return "F5 BIG-IP"
        case .fortinet:   return "FortiGate"
        case .array:      return "Array Networks"
        }
    }

    public var shortName: String {
        switch self {
        case .anyconnect: return "AnyConnect"
        case .nc:         return "Juniper NC"
        case .gp:         return "GlobalProtect"
        case .pulse:      return "Pulse"
        case .f5:         return "F5"
        case .fortinet:   return "FortiGate"
        case .array:      return "Array"
        }
    }
}

public enum TokenMode: String, Codable, CaseIterable, Sendable {
    case none, totp, hotp, yubioath

    public var displayName: String {
        switch self {
        case .none:     return "None"
        case .totp:     return "TOTP (authenticator app)"
        case .hotp:     return "HOTP counter"
        case .yubioath: return "Yubikey OATH"
        }
    }
}

/// How much of the system's name resolution the tunnel should claim.
public enum DNSMode: String, Codable, CaseIterable, Sendable {
    /// Whatever vpnc-script decides — usually split: the VPN resolver only
    /// covers the search domain the server pushed.
    case automatic
    /// Promote the VPN's resolver to handle every lookup.
    case allQueries

    public var displayName: String {
        switch self {
        case .automatic:  return "Split (as the server asks)"
        case .allQueries: return "Send all DNS through the VPN"
        }
    }
}

/// Everything the helper needs in order to launch openconnect. Encoded as JSON
/// and handed across XPC so the wire format stays a single `Data` blob.
public struct ConnectRequest: Codable, Sendable {
    public var server: String
    public var proto: VPNProtocol
    public var username: String?
    public var password: String?
    public var authgroup: String?
    /// `--servercert` pins the user has already chosen to trust.
    public var trustedCerts: [String]
    public var tokenMode: TokenMode
    public var tokenSecret: String?
    /// Extra `--form-entry` values, e.g. `["main:secondary_password": "…"]`.
    public var formEntries: [String: String]
    public var extraArguments: [String]
    public var disableDTLS: Bool
    public var verbose: Bool
    public var dnsMode: DNSMode
    /// Absolute path to vpnc-script, resolved by the app so the helper never
    /// guesses. There is no openconnect binary any more: the helper links the
    /// library and runs the session in-process.
    public var scriptPath: String

    public init(server: String,
                proto: VPNProtocol,
                username: String? = nil,
                password: String? = nil,
                authgroup: String? = nil,
                trustedCerts: [String] = [],
                tokenMode: TokenMode = .none,
                tokenSecret: String? = nil,
                formEntries: [String: String] = [:],
                extraArguments: [String] = [],
                disableDTLS: Bool = false,
                verbose: Bool = false,
                dnsMode: DNSMode = .automatic,
                scriptPath: String) {
        self.server = server
        self.proto = proto
        self.username = username
        self.password = password
        self.authgroup = authgroup
        self.trustedCerts = trustedCerts
        self.tokenMode = tokenMode
        self.tokenSecret = tokenSecret
        self.formEntries = formEntries
        self.extraArguments = extraArguments
        self.disableDTLS = disableDTLS
        self.verbose = verbose
        self.dnsMode = dnsMode
        self.scriptPath = scriptPath
    }

    private enum CodingKeys: String, CodingKey {
        case server, proto, username, password, authgroup, trustedCerts
        case tokenMode, tokenSecret, formEntries, extraArguments
        case disableDTLS, verbose, dnsMode, scriptPath
    }

    /// Decoded by the helper, which may be an older build; see ``ConnInfo``.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        server = try c.decode(String.self, forKey: .server)
        proto = try c.decodeIfPresent(VPNProtocol.self, forKey: .proto) ?? .anyconnect
        username = try c.decodeIfPresent(String.self, forKey: .username)
        password = try c.decodeIfPresent(String.self, forKey: .password)
        authgroup = try c.decodeIfPresent(String.self, forKey: .authgroup)
        trustedCerts = try c.decodeIfPresent([String].self, forKey: .trustedCerts) ?? []
        tokenMode = try c.decodeIfPresent(TokenMode.self, forKey: .tokenMode) ?? .none
        tokenSecret = try c.decodeIfPresent(String.self, forKey: .tokenSecret)
        formEntries = try c.decodeIfPresent([String: String].self,
                                            forKey: .formEntries) ?? [:]
        extraArguments = try c.decodeIfPresent([String].self,
                                               forKey: .extraArguments) ?? []
        disableDTLS = try c.decodeIfPresent(Bool.self, forKey: .disableDTLS) ?? false
        verbose = try c.decodeIfPresent(Bool.self, forKey: .verbose) ?? false
        dnsMode = try c.decodeIfPresent(DNSMode.self, forKey: .dnsMode) ?? .automatic
        scriptPath = try c.decode(String.self, forKey: .scriptPath)
    }
}

// MARK: - Connection state

public enum VPNStage: String, Codable, Sendable {
    case idle
    case launching
    case authenticating
    case negotiating
    case connected
    case reconnecting
    case disconnecting
    case failed
}

public struct ConnStats: Codable, Sendable, Equatable {
    public var rxBytes: UInt64
    public var txBytes: UInt64
    public var rxPackets: UInt64
    public var txPackets: UInt64

    public init(rxBytes: UInt64 = 0, txBytes: UInt64 = 0,
                rxPackets: UInt64 = 0, txPackets: UInt64 = 0) {
        self.rxBytes = rxBytes
        self.txBytes = txBytes
        self.rxPackets = rxPackets
        self.txPackets = txPackets
    }
}

public struct ConnInfo: Codable, Sendable, Equatable {
    public var interfaceName: String?
    public var ipv4: String?
    public var ipv6: String?
    public var cipher: String?
    public var transport: String?
    public var sessionExpiry: String?
    /// Resolvers macOS actually applied for this tunnel, read back after
    /// vpnc-script has run. Empty means DNS was not configured.
    public var dnsServers: [String] = []
    public var searchDomains: [String] = []
    /// False when the VPN's resolvers only cover its own search domains.
    public var dnsIsPrimary = false
    /// Set once we have actually looked; distinguishes "no DNS" from "not yet".
    public var dnsChecked = false

    public init() {}

    // The app and the helper are separate binaries and can briefly disagree on
    // the wire format — launchd keeps an older helper alive until it idles out.
    // Swift's synthesised decoder rejects missing keys outright, which would
    // silently drop every event, so decode defensively instead.
    private enum CodingKeys: String, CodingKey {
        case interfaceName, ipv4, ipv6, cipher, transport, sessionExpiry
        case dnsServers, searchDomains, dnsIsPrimary, dnsChecked
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        interfaceName = try c.decodeIfPresent(String.self, forKey: .interfaceName)
        ipv4 = try c.decodeIfPresent(String.self, forKey: .ipv4)
        ipv6 = try c.decodeIfPresent(String.self, forKey: .ipv6)
        cipher = try c.decodeIfPresent(String.self, forKey: .cipher)
        transport = try c.decodeIfPresent(String.self, forKey: .transport)
        sessionExpiry = try c.decodeIfPresent(String.self, forKey: .sessionExpiry)
        dnsServers = try c.decodeIfPresent([String].self, forKey: .dnsServers) ?? []
        searchDomains = try c.decodeIfPresent([String].self, forKey: .searchDomains) ?? []
        dnsIsPrimary = try c.decodeIfPresent(Bool.self, forKey: .dnsIsPrimary) ?? false
        dnsChecked = try c.decodeIfPresent(Bool.self, forKey: .dnsChecked) ?? false
    }
}

public struct PromptRequest: Codable, Sendable, Identifiable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case text, secret, choice, certTrust
    }

    public var id: String
    public var label: String
    public var kind: Kind
    public var choices: [String]
    /// For `.certTrust`, the `--servercert` pin openconnect suggested.
    public var certPin: String?
    /// Text the VPN server sent alongside this question — the login banner, an
    /// instruction, or the reason the previous attempt was rejected. Without it
    /// a re-prompt after a failure looks identical to the first one.
    public var context: [String]

    public init(id: String, label: String, kind: Kind,
                choices: [String] = [], certPin: String? = nil,
                context: [String] = []) {
        self.id = id
        self.label = label
        self.kind = kind
        self.choices = choices
        self.certPin = certPin
        self.context = context
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, kind, choices, certPin, context
    }

    /// Tolerates a helper that predates `context`; see ``ConnInfo``.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .text
        choices = try c.decodeIfPresent([String].self, forKey: .choices) ?? []
        certPin = try c.decodeIfPresent(String.self, forKey: .certPin)
        context = try c.decodeIfPresent([String].self, forKey: .context) ?? []
    }
}

public struct LogEntry: Codable, Sendable, Identifiable, Equatable {
    public enum Level: String, Codable, Sendable {
        case info, warning, error, debug
    }

    /// Who wrote the line. openconnect timestamps its own output when run with
    /// `--timestamp`; anything untimestamped came straight from the server.
    public enum Source: String, Codable, Sendable {
        case openconnect, server
    }

    public var id: UUID
    public var date: Date
    public var level: Level
    public var text: String
    public var source: Source

    public init(id: UUID = UUID(), date: Date, level: Level, text: String,
                source: Source = .openconnect) {
        self.id = id
        self.date = date
        self.level = level
        self.text = text
        self.source = source
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, level, text, source
    }

    /// Tolerates a helper that predates `source`; see ``ConnInfo``.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        level = try c.decodeIfPresent(Level.self, forKey: .level) ?? .info
        text = try c.decode(String.self, forKey: .text)
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .openconnect
    }
}

/// Everything the helper pushes back to the app, JSON encoded.
public enum HelperEvent: Codable, Sendable {
    case stage(VPNStage, detail: String?)
    case log(LogEntry)
    case stats(ConnStats)
    case info(ConnInfo)
    case prompt(PromptRequest)
    case banner(String)
    case terminated(code: Int32, reason: String?)
}

public extension HelperEvent {
    func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func decode(_ data: Data) -> HelperEvent? {
        try? JSONDecoder().decode(HelperEvent.self, from: data)
    }
}
