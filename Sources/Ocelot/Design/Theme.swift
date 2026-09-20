import OcelotKit
import SwiftUI

/// Colour tokens. Everything is defined as a dynamic `NSColor` so the whole app
/// follows the system appearance without a single `@Environment(\.colorScheme)`
/// check in the view layer.
enum Palette {
    private static func dynamic(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(rgb.0) / 255,
                           green: CGFloat(rgb.1) / 255,
                           blue: CGFloat(rgb.2) / 255,
                           alpha: 1)
        })
    }

    /// Warm off-white paper / warm charcoal.
    static let surface      = dynamic(light: (255, 253, 249), dark: (28, 26, 24))
    /// Cards sitting on `surface`.
    static let card         = dynamic(light: (255, 255, 255), dark: (38, 35, 33))
    static let cardHover    = dynamic(light: (252, 248, 241), dark: (46, 43, 40))
    static let stroke       = dynamic(light: (233, 226, 214), dark: (60, 56, 52))

    static let ink          = dynamic(light: (43, 38, 34), dark: (245, 241, 235))
    static let inkSoft      = dynamic(light: (122, 112, 102), dark: (166, 158, 148))
    static let inkFaint     = dynamic(light: (168, 158, 146), dark: (124, 117, 110))

    /// Ocelot amber — the brand colour.
    static let accent       = dynamic(light: (232, 143, 52),  dark: (242, 168, 87))
    static let accentSoft   = dynamic(light: (253, 240, 224), dark: (66, 50, 33))
    /// Connected.
    static let mint         = dynamic(light: (32, 178, 143),  dark: (64, 209, 173))
    static let mintSoft     = dynamic(light: (226, 247, 241), dark: (26, 58, 51))
    /// Trouble.
    static let coral        = dynamic(light: (231, 85, 74),   dark: (247, 118, 107))
    static let coralSoft    = dynamic(light: (253, 234, 232), dark: (72, 37, 34))
    /// Working on it.
    static let lavender     = dynamic(light: (128, 118, 214), dark: (159, 150, 235))
    static let lavenderSoft = dynamic(light: (238, 236, 252), dark: (48, 44, 74))

    /// Inner ear / nose / tongue.
    static let blush        = dynamic(light: (244, 162, 168), dark: (222, 140, 147))
    /// Ocelot pelt.
    static let pelt         = dynamic(light: (247, 200, 134), dark: (226, 176, 112))
    static let peltShade    = dynamic(light: (238, 176, 101), dark: (204, 150, 88))
    static let spot         = dynamic(light: (127, 84, 46),   dark: (96, 62, 34))
}

/// Type scale. Rounded everywhere — it is most of what makes the app read as
/// friendly rather than utilitarian.
extension Font {
    static func ocelot(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static let ocelotTitle    = ocelot(19, .bold)
    static let ocelotHeadline = ocelot(14, .semibold)
    static let ocelotBody     = ocelot(12.5, .regular)
    static let ocelotLabel    = ocelot(11, .medium)
    static let ocelotCaption  = ocelot(10, .medium)
    /// Stats want fixed-width digits so they stop jittering.
    static let ocelotNumber   = Font.system(size: 15, weight: .semibold, design: .rounded)
        .monospacedDigit()
    static let ocelotMono     = Font.system(size: 10.5, weight: .regular, design: .monospaced)
}

enum Metrics {
    static let radiusSmall: CGFloat = 9
    static let radius: CGFloat = 14
    static let radiusLarge: CGFloat = 20
    static let popoverWidth: CGFloat = 320
}

/// Maps connection state onto the palette so every surface agrees on what
/// "connected" looks like.
extension VPNStage {
    var tint: Color {
        switch self {
        case .idle:                        return Palette.inkFaint
        case .launching, .authenticating,
             .negotiating, .reconnecting:  return Palette.lavender
        case .connected:                   return Palette.mint
        case .disconnecting:               return Palette.inkSoft
        case .failed:                      return Palette.coral
        }
    }

    var softTint: Color {
        switch self {
        case .connected: return Palette.mintSoft
        case .failed:    return Palette.coralSoft
        case .launching, .authenticating,
             .negotiating, .reconnecting: return Palette.lavenderSoft
        default: return Palette.accentSoft
        }
    }

    var label: String {
        switch self {
        case .idle:           return "Not connected"
        case .launching:      return "Waking up"
        case .authenticating: return "Signing in"
        case .negotiating:    return "Negotiating"
        case .connected:      return "Connected"
        case .reconnecting:   return "Reconnecting"
        case .disconnecting:  return "Disconnecting"
        case .failed:         return "Couldn't connect"
        }
    }

    var isBusy: Bool {
        switch self {
        case .launching, .authenticating, .negotiating,
             .reconnecting, .disconnecting: return true
        default: return false
        }
    }
}
