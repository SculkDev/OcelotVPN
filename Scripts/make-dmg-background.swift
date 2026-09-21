#!/usr/bin/env swift
// Draws the disk image background, at 1x and 2x, and combines them into the
// multi-resolution TIFF Finder needs to render it crisply on a Retina display.
//
// Usage: swift Scripts/make-dmg-background.swift <output-directory>
import AppKit

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1] : "."
try FileManager.default.createDirectory(atPath: outputPath,
                                        withIntermediateDirectories: true)

// The window the DMG opens at, in points. Scripts/make-dmg.sh uses the same
// numbers, so the artwork and the icon positions cannot drift apart.
let windowWidth: CGFloat = 640
let windowHeight: CGFloat = 400

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255,
            blue: CGFloat(b) / 255, alpha: a)
}
let cream     = rgb(255, 253, 249)
let creamDeep = rgb(250, 242, 230)
let ink       = rgb(43, 38, 34)
let inkSoft   = rgb(140, 128, 116)
let amber     = rgb(232, 143, 52)

func draw(scale: CGFloat) {
    let w = windowWidth, h = windowHeight

    NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)

    // Warm paper, slightly deeper towards the bottom.
    NSGradient(colors: [cream, creamDeep])?
        .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: -90)

    // A soft amber wash behind the app icon, so the eye starts on the left.
    let washSize = w * 0.22
    NSGradient(colors: [amber.withAlphaComponent(0.11),
                        amber.withAlphaComponent(0)])?
        .draw(in: NSBezierPath(ovalIn: NSRect(x: w * 0.26 - washSize / 2,
                                              y: h * 0.42 - washSize / 2,
                                              width: washSize, height: washSize)),
              relativeCenterPosition: .zero)

    // Title.
    let title = NSMutableParagraphStyle()
    title.alignment = .center
    "Ocelot".draw(in: NSRect(x: 0, y: h - 86, width: w, height: 44),
                  withAttributes: [
                    .font: NSFont.systemFont(ofSize: 30, weight: .bold),
                    .foregroundColor: ink,
                    .paragraphStyle: title,
                  ])
    "Drag Ocelot into your Applications folder".draw(
        in: NSRect(x: 0, y: h - 112, width: w, height: 22),
        withAttributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: inkSoft,
            .paragraphStyle: title,
        ])

    // The arrow between the two icons. Icon centres are at y = h - 230 in
    // Finder's coordinates; this sits on the same line.
    let arrowY = h - 236
    let start = w * 0.38, end = w * 0.62
    let shaft = NSBezierPath()
    shaft.move(to: CGPoint(x: start, y: arrowY))
    shaft.line(to: CGPoint(x: end - 16, y: arrowY))
    shaft.lineWidth = 3
    shaft.lineCapStyle = .round
    shaft.setLineDash([1, 9], count: 2, phase: 0)
    amber.withAlphaComponent(0.55).setStroke()
    shaft.stroke()

    let head = NSBezierPath()
    head.move(to: CGPoint(x: end, y: arrowY))
    head.line(to: CGPoint(x: end - 16, y: arrowY + 9))
    head.line(to: CGPoint(x: end - 16, y: arrowY - 9))
    head.close()
    amber.setFill()
    head.fill()

    // A hairline along the bottom, so the window has a visible floor.
    rgb(233, 226, 214).setFill()
    NSRect(x: 0, y: 0, width: w, height: 1).fill()
}

for scale in [CGFloat(1), 2] {
    let pixels = NSSize(width: windowWidth * scale, height: windowHeight * scale)
    guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(pixels.width), pixelsHigh: Int(pixels.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        fatalError("could not allocate the bitmap")
    }
    // Deliberately *not* setting rep.size before drawing: doing so makes AppKit
    // scale the context itself, which then compounds with the scale below and
    // pushes everything off the canvas.
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(scale: scale)
    NSGraphicsContext.restoreGraphicsState()
    rep.size = NSSize(width: windowWidth, height: windowHeight)

    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("could not encode the background")
    }
    let suffix = scale == 1 ? "" : "@2x"
    try png.write(to: URL(fileURLWithPath: "\(outputPath)/background\(suffix).png"))
}

print("wrote background.png and background@2x.png to \(outputPath)")
