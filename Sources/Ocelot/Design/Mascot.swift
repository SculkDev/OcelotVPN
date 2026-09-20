import OcelotKit
import SwiftUI

/// The app's mascot: a small ocelot whose expression tracks the VPN state.
///
/// Deliberately static. An earlier version blinked and bobbed, but the motion
/// fought with SwiftUI's own transitions — it never started inside a sheet, and
/// the drawing distorted mid-animation. A still, correctly proportioned face
/// reads better than a wobbly one.
struct Mascot: View {
    var mood: Mood
    var size: CGFloat = 96

    enum Mood {
        case sleepy      // idle
        case curious     // connecting
        case happy       // connected
        case worried     // failed
        case waving      // waiting for input

        init(stage: VPNStage, awaitingPrompt: Bool) {
            if awaitingPrompt { self = .waving; return }
            switch stage {
            case .idle:          self = .sleepy
            case .connected:     self = .happy
            case .failed:        self = .worried
            case .disconnecting: self = .sleepy
            default:             self = .curious
            }
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(moodTint.opacity(0.14))

            // Whiskers sit behind the head so they emerge from under the cheeks.
            Whiskers()
                .stroke(Palette.spot.opacity(0.38),
                        style: StrokeStyle(lineWidth: size * 0.013, lineCap: .round))
                .frame(width: size * 0.92, height: size * 0.92)

            ears
            head
            spots
            eyes
            muzzle
        }
        .frame(width: size, height: size)
        .accessibilityLabel(accessibilityText)
    }

    // MARK: - Pieces

    private var head: some View {
        Ellipse()
            .fill(
                LinearGradient(colors: [Palette.pelt, Palette.peltShade],
                               startPoint: .top, endPoint: .bottom)
            )
            .frame(width: headWidth, height: headHeight)
    }

    private var headWidth: CGFloat { size * 0.62 }
    private var headHeight: CGFloat { size * 0.56 }

    private var ears: some View {
        ZStack {
            ear(side: -1)
            ear(side: 1)
        }
    }

    private func ear(side: CGFloat) -> some View {
        ZStack {
            Triangle()
                .fill(Palette.peltShade)
                .frame(width: size * 0.21, height: size * 0.23)
            Triangle()
                .fill(Palette.blush)
                .frame(width: size * 0.095, height: size * 0.11)
                .offset(y: size * 0.05)
        }
        // Flattened ears when something went wrong; perked otherwise.
        .rotationEffect(.degrees(Double(side) * (mood == .worried ? 42 : 16)))
        .offset(x: side * headWidth * 0.33, y: -headHeight * 0.46)
    }

    private var spots: some View {
        ZStack {
            spot(dx: -0.33, dy: -0.16, scale: 0.9)
            spot(dx: -0.39, dy:  0.04, scale: 0.65)
            spot(dx:  0.33, dy: -0.16, scale: 0.9)
            spot(dx:  0.39, dy:  0.04, scale: 0.65)
            spot(dx: -0.12, dy: -0.36, scale: 0.6)
            spot(dx:  0.12, dy: -0.36, scale: 0.6)
            spot(dx:  0.00, dy: -0.44, scale: 0.45)
        }
        .frame(width: headWidth, height: headHeight)
    }

    private func spot(dx: CGFloat, dy: CGFloat, scale: CGFloat) -> some View {
        Ellipse()
            .fill(Palette.spot.opacity(0.30))
            .frame(width: headWidth * 0.13 * scale, height: headHeight * 0.10 * scale)
            .offset(x: headWidth * dx, y: headHeight * dy)
    }

    // MARK: - Face

    private var eyeWidth: CGFloat { size * 0.115 }

    private var eyes: some View {
        HStack(spacing: size * 0.14) {
            eye(side: -1)
            eye(side: 1)
        }
        .offset(y: -size * 0.025)
    }

    @ViewBuilder
    private func eye(side: CGFloat) -> some View {
        switch mood {
        case .happy:
            // ^ ^ — a contented squint.
            ArcCurve(peakUp: true)
                .stroke(Palette.spot,
                        style: StrokeStyle(lineWidth: size * 0.026, lineCap: .round))
                .frame(width: eyeWidth, height: eyeWidth * 0.46)

        case .sleepy:
            Capsule()
                .fill(Palette.spot)
                .frame(width: eyeWidth * 0.95, height: size * 0.021)

        case .worried:
            ZStack {
                openEye(pupilScale: 0.40)
                // A raised inner brow reads as concern; a lowered one reads as
                // anger, which is not what a failed connection should look like.
                Capsule()
                    .fill(Palette.spot)
                    .frame(width: eyeWidth * 0.8, height: size * 0.019)
                    .rotationEffect(.degrees(side * 16))
                    .offset(y: -eyeWidth * 0.82)
            }

        case .curious, .waving:
            openEye(pupilScale: 0.52)
        }
    }

    private func openEye(pupilScale: CGFloat) -> some View {
        ZStack {
            Ellipse()
                .fill(.white)
                .frame(width: eyeWidth, height: eyeWidth * 1.1)
            Ellipse()
                .fill(Palette.spot)
                .frame(width: eyeWidth * pupilScale, height: eyeWidth * pupilScale * 1.45)
            Circle()
                .fill(.white.opacity(0.9))
                .frame(width: eyeWidth * 0.19)
                .offset(x: eyeWidth * 0.13, y: -eyeWidth * 0.21)
        }
    }

    private var muzzle: some View {
        VStack(spacing: size * 0.016) {
            Nose()
                .fill(Palette.blush)
                .frame(width: size * 0.072, height: size * 0.058)
            mouth
        }
        .offset(y: size * 0.135)
    }

    @ViewBuilder
    private var mouth: some View {
        switch mood {
        case .happy, .waving:
            ArcCurve(peakUp: false)
                .stroke(Palette.spot.opacity(0.7),
                        style: StrokeStyle(lineWidth: size * 0.021, lineCap: .round))
                .frame(width: size * 0.115, height: size * 0.042)
        case .worried:
            ArcCurve(peakUp: true)
                .stroke(Palette.spot.opacity(0.7),
                        style: StrokeStyle(lineWidth: size * 0.021, lineCap: .round))
                .frame(width: size * 0.10, height: size * 0.034)
                .offset(y: size * 0.014)
        case .sleepy, .curious:
            Capsule()
                .fill(Palette.spot.opacity(0.6))
                .frame(width: size * 0.05, height: size * 0.017)
        }
    }

    // MARK: - Appearance

    private var moodTint: Color {
        switch mood {
        case .sleepy:  return Palette.inkFaint
        case .curious: return Palette.lavender
        case .happy:   return Palette.mint
        case .worried: return Palette.coral
        case .waving:  return Palette.accent
        }
    }

    private var accessibilityText: String {
        switch mood {
        case .sleepy:  return "Ocelot napping — not connected"
        case .curious: return "Ocelot working — connecting"
        case .happy:   return "Ocelot happy — connected"
        case .worried: return "Ocelot worried — connection problem"
        case .waving:  return "Ocelot waiting for your input"
        }
    }
}

// MARK: - Shapes

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A single arc that fills its rect exactly: `∩` when `peakUp`, `∪` otherwise.
///
/// The control point is placed so the curve's midpoint lands on the far edge —
/// for a quadratic Bézier that means overshooting by the full height, since the
/// point at t=0.5 is only half way to the control.
struct ArcCurve: Shape {
    var peakUp: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if peakUp {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                              control: CGPoint(x: rect.midX, y: rect.minY - rect.height))
        } else {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                              control: CGPoint(x: rect.midX, y: rect.maxY + rect.height))
        }
        return path
    }
}

/// Three whiskers each side, angled out from the cheeks. Drawn as one shape so
/// the geometry stays exact instead of being nudged around with offsets.
struct Whiskers: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = rect.midX
        let cy = rect.midY + rect.height * 0.08
        let inner = rect.width * 0.20
        let outer = rect.width * 0.46

        for side in [CGFloat(-1), 1] {
            for (index, tilt) in [CGFloat(-0.07), 0, 0.07].enumerated() {
                let shorten = index == 1 ? CGFloat(0) : rect.width * 0.04
                path.move(to: CGPoint(x: cx + side * inner,
                                      y: cy + rect.height * tilt * 0.5))
                path.addLine(to: CGPoint(x: cx + side * (outer - shorten),
                                         y: cy + rect.height * tilt * 1.6))
            }
        }
        return path
    }
}

/// A small heart, used for the nose.
struct Nose: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width, h = rect.height
        path.move(to: CGPoint(x: w / 2, y: h))
        path.addCurve(to: CGPoint(x: 0, y: h * 0.28),
                      control1: CGPoint(x: w * 0.38, y: h * 0.82),
                      control2: CGPoint(x: 0, y: h * 0.62))
        path.addArc(center: CGPoint(x: w * 0.25, y: h * 0.28),
                    radius: w * 0.25,
                    startAngle: .degrees(180), endAngle: .degrees(0),
                    clockwise: false)
        path.addArc(center: CGPoint(x: w * 0.75, y: h * 0.28),
                    radius: w * 0.25,
                    startAngle: .degrees(180), endAngle: .degrees(0),
                    clockwise: false)
        path.addCurve(to: CGPoint(x: w / 2, y: h),
                      control1: CGPoint(x: w, y: h * 0.62),
                      control2: CGPoint(x: w * 0.62, y: h * 0.82))
        path.closeSubpath()
        return path
    }
}
