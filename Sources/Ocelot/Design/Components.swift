import OcelotKit
import SwiftUI

// MARK: - Containers

/// A soft card. Used for every grouped block in the app.
struct Card<Content: View>: View {
    var padding: CGFloat = 12
    var tint: Color?
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .fill(tint ?? Palette.card)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(Palette.stroke, lineWidth: 1)
            }
    }
}

struct SectionLabel: View {
    var text: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.ocelotCaption)
                .tracking(0.7)
                .foregroundStyle(Palette.inkFaint)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.inkFaint)
            }
        }
    }
}

// MARK: - Status

/// Small state chip, e.g. "Connected" or "DTLS".
struct Pill: View {
    var text: String
    var color: Color
    var background: Color?
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .bold))
            }
            Text(text)
                .font(.ocelotCaption)
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background {
            Capsule().fill(background ?? color.opacity(0.14))
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// The breathing dot that says "something is happening".
struct PulseDot: View {
    var color: Color
    var active: Bool
    var size: CGFloat = 8

    @State private var pulsing = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay {
                Circle()
                    .stroke(color, lineWidth: 1.5)
                    .scaleEffect(pulsing ? 2.4 : 1)
                    .opacity(pulsing ? 0 : 0.8)
            }
            .onAppear { if active { pulsing = true } }
            .onChange(of: active) { _, now in pulsing = now }
            .animation(active
                       ? .easeOut(duration: 1.3).repeatForever(autoreverses: false)
                       : .default,
                       value: pulsing)
    }
}

// MARK: - Buttons

/// The big primary action. Fills with the state tint and gains a subtle lift on
/// hover so it feels tappable.
struct ChunkyButton: View {
    var title: String
    var icon: String
    var tint: Color
    var busy: Bool = false
    var action: () -> Void

    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .bold))
                }
                Text(title)
                    .font(.ocelot(13, .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .fill(
                        LinearGradient(colors: [tint.opacity(hovering ? 1 : 0.92), tint],
                                       startPoint: .top, endPoint: .bottom)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.22), lineWidth: 1)
            }
            .shadow(color: tint.opacity(hovering ? 0.35 : 0.2),
                    radius: hovering ? 9 : 5, y: hovering ? 4 : 2)
            .scaleEffect(pressed ? 0.98 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
    }
}

/// A quiet secondary button: icon plus optional label, no fill until hovered.
struct GhostButton: View {
    var title: String?
    var icon: String
    var tint: Color = Palette.inkSoft
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                if let title {
                    Text(title).font(.ocelotLabel)
                }
            }
            .foregroundStyle(hovering ? Palette.ink : tint)
            .padding(.horizontal, title == nil ? 6 : 9)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radiusSmall, style: .continuous)
                    .fill(hovering ? Palette.cardHover : .clear)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Data display

/// Throughput history, drawn as a filled area. Scales to the window so a busy
/// tunnel and an idle one both read clearly.
///
/// The path geometry lives in ``SparklineGeometry`` so it can be unit tested.
struct Sparkline: View {
    var samples: [Double]
    var tint: Color
    var mirrored: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if samples.count > 1 {
                    Path(SparklineGeometry.fillPath(samples: samples, size: geo.size))
                        .fill(
                            LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.02)],
                                           startPoint: .top, endPoint: .bottom)
                        )

                    Path(SparklineGeometry.linePath(samples: samples, size: geo.size))
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.6,
                                                         lineCap: .round,
                                                         lineJoin: .round))
                }
            }
            .scaleEffect(y: mirrored ? -1 : 1, anchor: .center)
        }
    }
}

/// Download above the midline, upload below it. Overlaying the two curves in
/// one band looked prettier but made it impossible to tell which was which.
struct ThroughputChart: View {
    var rxSamples: [Double]
    var txSamples: [Double]
    var height: CGFloat = 40

    var body: some View {
        VStack(spacing: 1) {
            Sparkline(samples: rxSamples, tint: Palette.mint)
                .frame(height: (height - 1) / 2)
            Sparkline(samples: txSamples, tint: Palette.lavender, mirrored: true)
                .frame(height: (height - 1) / 2)
        }
        .frame(height: height)
    }
}

/// One labelled number, e.g. download rate.
struct StatTile: View {
    var icon: String
    var label: String
    var value: String
    var detail: String?
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                Text(label.uppercased())
                    .font(.ocelotCaption)
                    .tracking(0.5)
            }
            .foregroundStyle(tint)

            Text(value)
                .font(.ocelotNumber)
                .foregroundStyle(Palette.ink)

            if let detail {
                Text(detail)
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.inkFaint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Key/value line used in the details list.
struct DetailRow: View {
    var label: String
    var value: String?
    var monospaced: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.ocelotLabel)
                .foregroundStyle(Palette.inkSoft)
            Spacer(minLength: 10)
            Text(value ?? "—")
                .font(monospaced ? .ocelotMono : .ocelotLabel)
                .foregroundStyle(value == nil ? Palette.inkFaint : Palette.ink)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Formatting

enum Fmt {
    static func bytes(_ value: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = Double(value)
        var unit = 0
        while v >= 1024, unit < units.count - 1 { v /= 1024; unit += 1 }
        return unit == 0
            ? "\(Int(v)) B"
            : String(format: v >= 100 ? "%.0f %@" : "%.1f %@", v, units[unit])
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        bytes(UInt64(max(bytesPerSecond, 0))) + "/s"
    }

    static func duration(_ interval: TimeInterval) -> String {
        let total = Int(max(interval, 0))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }
}
