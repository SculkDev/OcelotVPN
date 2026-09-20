import AppKit
import OcelotKit

/// The status bar icon, drawn with Core Graphics as a **template** image.
///
/// It used to be a SwiftUI view handed to `MenuBarExtra`, but its colours came
/// from the palette, which resolves against the *app's* appearance rather than
/// the menu bar's — so on some wallpapers the cat was drawn in a colour almost
/// identical to its background and simply could not be seen. A template image
/// has no colour of its own: macOS masks it and guarantees contrast, in light
/// mode, dark mode, and over any desktop picture.
///
/// State is therefore carried by *shape* alone: an outlined head when idle, a
/// filled one when connected, a dot above when busy, a bar when there is a
/// problem.
enum MenuBarIcon {
    static func image(stage: VPNStage, awaitingPrompt: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            draw(stage: stage, awaitingPrompt: awaitingPrompt, size: size)
            return true
        }
        // Everything is drawn in black; the alpha channel is the mask.
        image.isTemplate = true
        return image
    }

    private static func draw(stage: VPNStage, awaitingPrompt: Bool, size: NSSize) {
        let w = size.width, h = size.height
        let filled = stage == .connected
        let busy = stage.isBusy || awaitingPrompt
        // Anything drawn above the head needs headroom, or it merges into the
        // ears and reads as an antenna.
        let hasBadge = busy || stage == .failed
        let top = hasBadge ? h * 0.78 : h * 0.92
        let bottom = h * 0.10
        let headHeight = top - bottom

        let head = NSBezierPath()
        // Left ear, over the skull, right ear.
        head.move(to: CGPoint(x: w * 0.22, y: bottom + headHeight * 0.62))
        head.line(to: CGPoint(x: w * 0.19, y: top))
        head.line(to: CGPoint(x: w * 0.42, y: bottom + headHeight * 0.80))
        head.curve(to: CGPoint(x: w * 0.58, y: bottom + headHeight * 0.80),
                   controlPoint1: CGPoint(x: w * 0.47, y: bottom + headHeight * 0.86),
                   controlPoint2: CGPoint(x: w * 0.53, y: bottom + headHeight * 0.86))
        head.line(to: CGPoint(x: w * 0.81, y: top))
        head.line(to: CGPoint(x: w * 0.78, y: bottom + headHeight * 0.62))
        // Right cheek down to the chin and back up the left.
        head.curve(to: CGPoint(x: w * 0.50, y: bottom),
                   controlPoint1: CGPoint(x: w * 0.88, y: bottom + headHeight * 0.26),
                   controlPoint2: CGPoint(x: w * 0.72, y: bottom))
        head.curve(to: CGPoint(x: w * 0.22, y: bottom + headHeight * 0.62),
                   controlPoint1: CGPoint(x: w * 0.28, y: bottom),
                   controlPoint2: CGPoint(x: w * 0.12, y: bottom + headHeight * 0.26))
        head.close()

        NSColor.black.setStroke()
        NSColor.black.setFill()

        if filled {
            head.fill()
            // Knock the eyes out of the filled head so it still reads as a cat.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for dx in [CGFloat(0.40), 0.60] {
                let eye = NSBezierPath(ovalIn: CGRect(
                    x: w * dx - w * 0.055, y: bottom + headHeight * 0.44,
                    width: w * 0.11, height: h * 0.11))
                eye.fill()
            }
            NSGraphicsContext.current?.compositingOperation = .sourceOver
        } else {
            head.lineWidth = w * 0.075
            head.lineJoinStyle = .round
            head.stroke()

            if stage == .idle {
                // Closed eyes: asleep.
                let lids = NSBezierPath()
                lids.move(to: CGPoint(x: w * 0.36, y: bottom + headHeight * 0.50))
                lids.line(to: CGPoint(x: w * 0.45, y: bottom + headHeight * 0.50))
                lids.move(to: CGPoint(x: w * 0.55, y: bottom + headHeight * 0.50))
                lids.line(to: CGPoint(x: w * 0.64, y: bottom + headHeight * 0.50))
                lids.lineWidth = w * 0.065
                lids.lineCapStyle = .round
                lids.stroke()
            } else {
                for dx in [CGFloat(0.40), 0.60] {
                    NSBezierPath(ovalIn: CGRect(
                        x: w * dx - w * 0.05, y: bottom + headHeight * 0.45,
                        width: w * 0.10, height: h * 0.10)).fill()
                }
            }
        }

        if busy {
            NSBezierPath(ovalIn: CGRect(x: w * 0.5 - w * 0.09, y: h * 0.82,
                                        width: w * 0.18, height: w * 0.18)).fill()
        } else if stage == .failed {
            // A short bar reads as "attention" without needing colour.
            let bar = NSBezierPath(roundedRect: CGRect(x: w * 0.5 - w * 0.055,
                                                       y: h * 0.82,
                                                       width: w * 0.11, height: h * 0.16),
                                   xRadius: w * 0.055, yRadius: w * 0.055)
            bar.fill()
        }
    }
}
