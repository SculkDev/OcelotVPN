#!/usr/bin/env swift
// Renders Ocelot's app icon into an .iconset directory.
// Usage: swift Scripts/make-icon.swift <output.iconset>
import AppKit

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1] : "Ocelot.iconset"
try? FileManager.default.createDirectory(atPath: outputPath,
                                        withIntermediateDirectories: true)

// Palette, matching Design/Theme.swift.
func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255,
            blue: CGFloat(b) / 255, alpha: a)
}
let amber      = rgb(240, 154, 58)
let amberDeep  = rgb(220, 121, 40)
let cream      = rgb(255, 246, 232)
let creamShade = rgb(247, 224, 194)
let spotBrown  = rgb(120, 76, 40)
let blush      = rgb(244, 156, 163)

func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, radius: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
    path.appendArc(from: b, to: c, radius: radius)
    path.appendArc(from: c, to: a, radius: radius)
    path.appendArc(from: a, to: b, radius: radius)
    path.close()
    return path
}

/// Draws the icon into the current graphics context at `size` × `size`.
func draw(size s: CGFloat) {
    // macOS icons leave a margin around the art.
    let inset = s * 0.086
    let box = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)

    // Squircle background.
    let background = NSBezierPath(roundedRect: box,
                                  xRadius: box.width * 0.225,
                                  yRadius: box.width * 0.225)
    NSGradient(colors: [amber, amberDeep])?.draw(in: background, angle: -90)

    // A soft highlight across the top so the face has something to sit on.
    background.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.22),
                        NSColor.white.withAlphaComponent(0)])?
        .draw(in: NSBezierPath(rect: CGRect(x: box.minX, y: box.midY,
                                            width: box.width, height: box.height / 2)),
              angle: -90)

    let cx = box.midX
    let cy = box.midY - box.height * 0.015
    let headW = box.width * 0.62
    let headH = box.height * 0.54

    // Ears, drawn before the head so their bases tuck underneath.
    for sign in [-1.0, 1.0] as [CGFloat] {
        let baseX = cx + sign * headW * 0.30
        let tipX  = cx + sign * headW * 0.50
        let outer = triangle(CGPoint(x: baseX - headW * 0.14, y: cy + headH * 0.30),
                             CGPoint(x: tipX, y: cy + headH * 0.86),
                             CGPoint(x: baseX + headW * 0.15, y: cy + headH * 0.34),
                             radius: s * 0.02)
        cream.setFill()
        outer.fill()

        let inner = triangle(CGPoint(x: baseX - headW * 0.055, y: cy + headH * 0.40),
                             CGPoint(x: tipX - sign * headW * 0.045, y: cy + headH * 0.70),
                             CGPoint(x: baseX + headW * 0.075, y: cy + headH * 0.42),
                             radius: s * 0.012)
        blush.setFill()
        inner.fill()
    }

    // Head.
    let head = NSBezierPath(ovalIn: CGRect(x: cx - headW / 2, y: cy - headH / 2,
                                           width: headW, height: headH))
    NSGradient(colors: [cream, creamShade])?.draw(in: head, angle: -90)

    // Pelt spots.
    let spots: [(CGFloat, CGFloat, CGFloat)] = [
        (-0.31, 0.10, 1.0), (-0.36, -0.06, 0.7), (0.31, 0.10, 1.0),
        (0.36, -0.06, 0.7), (-0.11, 0.30, 0.6), (0.11, 0.30, 0.6),
        (-0.40, 0.22, 0.5), (0.40, 0.22, 0.5),
    ]
    spotBrown.withAlphaComponent(0.28).setFill()
    for (dx, dy, scale) in spots {
        let w = headW * 0.13 * scale
        let h = headH * 0.10 * scale
        NSBezierPath(ovalIn: CGRect(x: cx + headW * dx - w / 2,
                                    y: cy + headH * dy - h / 2,
                                    width: w, height: h)).fill()
    }

    // Eyes: contented squints, the same expression the mascot wears when
    // connected.
    spotBrown.setStroke()
    for sign in [-1.0, 1.0] as [CGFloat] {
        let eye = NSBezierPath()
        let ex = cx + sign * headW * 0.19
        let ey = cy + headH * 0.06
        let w = headW * 0.13
        eye.move(to: CGPoint(x: ex - w / 2, y: ey))
        eye.curve(to: CGPoint(x: ex + w / 2, y: ey),
                  controlPoint1: CGPoint(x: ex - w * 0.2, y: ey + w * 0.55),
                  controlPoint2: CGPoint(x: ex + w * 0.2, y: ey + w * 0.55))
        eye.lineWidth = s * 0.018
        eye.lineCapStyle = .round
        eye.stroke()
    }

    // Heart nose.
    let noseW = headW * 0.13
    let noseH = headH * 0.11
    let nose = NSBezierPath()
    let nx = cx, ny = cy - headH * 0.17
    nose.move(to: CGPoint(x: nx, y: ny - noseH * 0.55))
    nose.curve(to: CGPoint(x: nx - noseW / 2, y: ny + noseH * 0.18),
               controlPoint1: CGPoint(x: nx - noseW * 0.30, y: ny - noseH * 0.35),
               controlPoint2: CGPoint(x: nx - noseW / 2, y: ny - noseH * 0.05))
    nose.appendArc(withCenter: CGPoint(x: nx - noseW * 0.25, y: ny + noseH * 0.18),
                   radius: noseW * 0.25, startAngle: 180, endAngle: 0)
    nose.appendArc(withCenter: CGPoint(x: nx + noseW * 0.25, y: ny + noseH * 0.18),
                   radius: noseW * 0.25, startAngle: 180, endAngle: 0)
    nose.curve(to: CGPoint(x: nx, y: ny - noseH * 0.55),
               controlPoint1: CGPoint(x: nx + noseW / 2, y: ny - noseH * 0.05),
               controlPoint2: CGPoint(x: nx + noseW * 0.30, y: ny - noseH * 0.35))
    nose.close()
    blush.setFill()
    nose.fill()

    // Smile.
    let smile = NSBezierPath()
    smile.move(to: CGPoint(x: cx - headW * 0.075, y: cy - headH * 0.285))
    smile.curve(to: CGPoint(x: cx + headW * 0.075, y: cy - headH * 0.285),
                controlPoint1: CGPoint(x: cx - headW * 0.035, y: cy - headH * 0.35),
                controlPoint2: CGPoint(x: cx + headW * 0.035, y: cy - headH * 0.35))
    smile.lineWidth = s * 0.016
    smile.lineCapStyle = .round
    spotBrown.withAlphaComponent(0.8).setStroke()
    smile.stroke()

    // Whiskers.
    spotBrown.withAlphaComponent(0.45).setStroke()
    for sign in [-1.0, 1.0] as [CGFloat] {
        for (index, dy) in [0.06, 0.0, -0.06].enumerated() {
            let whisker = NSBezierPath()
            let startX = cx + sign * headW * 0.30
            let y = cy - headH * 0.14 + headH * CGFloat(dy)
            whisker.move(to: CGPoint(x: startX, y: y))
            whisker.line(to: CGPoint(x: startX + sign * headW * (0.30 - CGFloat(abs(index - 1)) * 0.05),
                                     y: y + headH * CGFloat(dy) * 0.8))
            whisker.lineWidth = s * 0.012
            whisker.lineCapStyle = .round
            whisker.stroke()
        }
    }
}

// The sizes `iconutil` expects in an .iconset directory.
let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

for variant in variants {
    let pixels = variant.pixels
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                    pixelsWide: pixels, pixelsHigh: pixels,
                                    bitsPerSample: 8, samplesPerPixel: 4,
                                    hasAlpha: true, isPlanar: false,
                                    colorSpaceName: .deviceRGB,
                                    bytesPerRow: 0, bitsPerPixel: 0) else {
        fatalError("could not allocate bitmap")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(size: CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("could not encode \(variant.name)")
    }
    try data.write(to: URL(fileURLWithPath: "\(outputPath)/\(variant.name).png"))
}

print("wrote \(variants.count) icon variants to \(outputPath)")
