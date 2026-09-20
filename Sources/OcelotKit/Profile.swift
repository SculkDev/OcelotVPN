import Foundation

/// A saved VPN destination. Secrets never live here — only a flag saying that
/// something is in the keychain under this profile's id.
public struct Profile: Codable, Identifiable, Hashable {
    public var id: UUID
    public var name: String
    public var server: String
    public var proto: VPNProtocol
    public var username: String
    public var authgroup: String
    public var tokenMode: TokenMode
    public var hasSavedPassword: Bool
    public var hasSavedTokenSecret: Bool
    /// `--servercert` pins the user has accepted for this server.
    public var trustedCerts: [String]
    public var disableDTLS: Bool
    public var extraArguments: [String]
    /// Emoji shown in the profile list — cheap, effective personalisation.
    public var emoji: String
    public var connectAtLaunch: Bool
    public var lastConnected: Date?
    /// Whether to claim all name resolution or leave vpnc-script's split setup
    /// alone. See ``DNSMode``.
    public var dnsMode: DNSMode

    public init(id: UUID = UUID(),
         name: String = "",
         server: String = "",
         proto: VPNProtocol = .anyconnect,
         username: String = "",
         authgroup: String = "",
         tokenMode: TokenMode = .none,
         hasSavedPassword: Bool = false,
         hasSavedTokenSecret: Bool = false,
         trustedCerts: [String] = [],
         disableDTLS: Bool = false,
         extraArguments: [String] = [],
         emoji: String = "🐾",
         connectAtLaunch: Bool = false,
         lastConnected: Date? = nil,
         dnsMode: DNSMode = .automatic) {
        self.id = id
        self.name = name
        self.server = server
        self.proto = proto
        self.username = username
        self.authgroup = authgroup
        self.tokenMode = tokenMode
        self.hasSavedPassword = hasSavedPassword
        self.hasSavedTokenSecret = hasSavedTokenSecret
        self.trustedCerts = trustedCerts
        self.disableDTLS = disableDTLS
        self.extraArguments = extraArguments
        self.emoji = emoji
        self.connectAtLaunch = connectAtLaunch
        self.lastConnected = lastConnected
        self.dnsMode = dnsMode
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, server, proto, username, authgroup, tokenMode
        case hasSavedPassword, hasSavedTokenSecret, trustedCerts, disableDTLS
        case extraArguments, emoji, connectAtLaunch, lastConnected, dnsMode
    }

    /// Profiles are read back from JSON written by older builds. Swift's
    /// synthesised decoder treats a missing key as a hard error, which would
    /// throw away the user's entire profile list the first time a field is
    /// added, so every optional-by-convention field is decoded defensively.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        server = try c.decodeIfPresent(String.self, forKey: .server) ?? ""
        proto = try c.decodeIfPresent(VPNProtocol.self, forKey: .proto) ?? .anyconnect
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        authgroup = try c.decodeIfPresent(String.self, forKey: .authgroup) ?? ""
        tokenMode = try c.decodeIfPresent(TokenMode.self, forKey: .tokenMode) ?? .none
        hasSavedPassword = try c.decodeIfPresent(Bool.self,
                                                 forKey: .hasSavedPassword) ?? false
        hasSavedTokenSecret = try c.decodeIfPresent(Bool.self,
                                                    forKey: .hasSavedTokenSecret) ?? false
        trustedCerts = try c.decodeIfPresent([String].self, forKey: .trustedCerts) ?? []
        disableDTLS = try c.decodeIfPresent(Bool.self, forKey: .disableDTLS) ?? false
        extraArguments = try c.decodeIfPresent([String].self,
                                               forKey: .extraArguments) ?? []
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "🐾"
        connectAtLaunch = try c.decodeIfPresent(Bool.self,
                                                forKey: .connectAtLaunch) ?? false
        lastConnected = try c.decodeIfPresent(Date.self, forKey: .lastConnected)
        dnsMode = try c.decodeIfPresent(DNSMode.self, forKey: .dnsMode) ?? .automatic
    }

    /// Name to show when the user has not given one.
    public var displayName: String {
        if !name.isEmpty { return name }
        if !server.isEmpty { return server }
        return "New profile"
    }

    public var isUsable: Bool { !server.isEmpty }

    public static let emojiChoices = ["🐾", "🏢", "🏠", "🔬", "🧪", "🚀", "🌍", "🔐",
                               "💼", "🧑‍💻", "☁️", "🐟", "🌱", "⚡️", "🎓", "🛰️"]
}
