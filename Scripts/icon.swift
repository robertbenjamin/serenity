// Draws Assets/AppIcon.icns: swift Scripts/icon.swift
import AppKit

func icon(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let unit = CGFloat(pixels) / 1024
    let plate = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    let shape = NSBezierPath(roundedRect: plate, xRadius: 185 * unit, yRadius: 185 * unit)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 20 * unit
    shadow.shadowOffset = NSSize(width: 0, height: -10 * unit)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(
        starting: NSColor(srgbRed: 0.45, green: 0.83, blue: 0.56, alpha: 1),
        ending: NSColor(srgbRed: 0.09, green: 0.52, blue: 0.36, alpha: 1)
    )!.draw(in: shape, angle: -90)

    // An own leaf shape: Apple's terms do not allow SF Symbols in app icons.
    let s = 235 * unit
    let leaf = NSBezierPath()
    leaf.move(to: NSPoint(x: -s, y: -s))
    leaf.curve(to: NSPoint(x: s, y: s), controlPoint1: NSPoint(x: -1.25 * s, y: 0.45 * s), controlPoint2: NSPoint(x: -0.1 * s, y: 1.2 * s))
    leaf.curve(to: NSPoint(x: -s, y: -s), controlPoint1: NSPoint(x: 1.2 * s, y: -0.1 * s), controlPoint2: NSPoint(x: 0.45 * s, y: -1.25 * s))
    let rib = NSBezierPath()
    rib.move(to: NSPoint(x: -1.3 * s, y: -1.3 * s))
    rib.curve(to: NSPoint(x: 0.5 * s, y: 0.5 * s), controlPoint1: NSPoint(x: -0.7 * s, y: -0.8 * s), controlPoint2: NSPoint(x: -0.1 * s, y: -0.05 * s))
    rib.lineWidth = 34 * unit
    rib.lineCapStyle = .round
    let center = AffineTransform(translationByX: plate.midX + 20 * unit, byY: plate.midY + 20 * unit)
    leaf.transform(using: center)
    rib.transform(using: center)
    NSColor.white.setFill()
    leaf.fill()
    NSColor.white.setStroke()
    rib.stroke()
    NSGraphicsContext.saveGraphicsState()
    leaf.addClip()
    NSColor(srgbRed: 0.16, green: 0.6, blue: 0.42, alpha: 1).setStroke()
    rib.lineWidth = 26 * unit
    rib.stroke()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = URL(filePath: NSTemporaryDirectory()).appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try icon(pixels: points).write(to: set.appending(path: "icon_\(points)x\(points).png"))
    try icon(pixels: points * 2).write(to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", set.path, "-o", "Assets/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
