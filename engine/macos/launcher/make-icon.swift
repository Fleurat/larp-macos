// Draws Play.app's icon (original artwork: no game art, no SF Symbols) and writes AppIcon.icns beside this file:
// a plain gear on brown, a settings app's look, so it does not compete with the game's own icon.
// Maintainers, after changing the drawing:  swift make-icon.swift   (Apple's Command Line Tools)
// A 1024-point canvas on Apple's macOS icon grid: the rounded square is 824 points, 100 in from each edge.

import AppKit

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

/// A gear: `teeth` flat-topped teeth between radius `root` and `tip`, its corners rounded by `round`.
func gear(center c: NSPoint, teeth: Int, tip: CGFloat, root: CGFloat, round: CGFloat) -> NSBezierPath {
    var pts: [NSPoint] = []
    let step = 2 * CGFloat.pi / CGFloat(teeth)
    for i in 0..<teeth {
        let a = CGFloat(i) * step + .pi / 2
        // the tooth is a little narrower at its tip than at its root
        for (angle, r) in [(a - step * 0.30, root), (a - step * 0.19, tip), (a + step * 0.19, tip), (a + step * 0.30, root)] {
            pts.append(NSPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle)))
        }
    }
    let path = NSBezierPath()
    func toward(_ a: NSPoint, _ b: NSPoint, _ d: CGFloat) -> NSPoint {
        let dx = b.x - a.x, dy = b.y - a.y, l = (dx * dx + dy * dy).squareRoot()
        let t = min(d, l / 2) / l
        return NSPoint(x: a.x + dx * t, y: a.y + dy * t)
    }
    for i in 0..<pts.count {
        let p = pts[i], prev = pts[(i + pts.count - 1) % pts.count], next = pts[(i + 1) % pts.count]
        let a = toward(p, prev, round), b = toward(p, next, round)
        if i == 0 { path.move(to: a) } else { path.line(to: a) }
        path.curve(to: b, controlPoint1: p, controlPoint2: p)
    }
    path.close()
    return path
}

func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: size / 1024, y: size / 1024)

    // The body: espresso brown, nearly even, with a soft shadow under it.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor(white: 0, alpha: 0.32).cgColor)
    NSColor.black.setFill(); shape.fill()
    ctx.restoreGState()
    NSGradient(colors: [rgb(66, 44, 30), rgb(52, 34, 22)])!.draw(in: shape, angle: -90)
    NSColor(white: 1, alpha: 0.08).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184)
    rim.lineWidth = 4; rim.stroke()

    // The gear: flat cream, with a hole that shows the brown through.
    let c = NSPoint(x: 512, y: 512)
    let g = gear(center: c, teeth: 9, tip: 318, root: 262, round: 14)
    g.append(NSBezierPath(ovalIn: NSRect(x: c.x - 108, y: c.y - 108, width: 216, height: 216)))
    g.windingRule = .evenOdd
    rgb(226, 210, 188).setFill()
    g.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let set = fm.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! draw(CGFloat(points * scale)).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
}
try! draw(1024).representation(using: .png, properties: [:])!.write(to: fm.temporaryDirectory.appendingPathComponent("AppIcon-1024.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", here.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "wrote \(here.appendingPathComponent("AppIcon.icns").path)" : "iconutil failed")
