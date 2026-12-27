// Draws the app icon: swift scripts/make-icon.swift <output.iconset>
import AppKit
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func c(_ h: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
/// Two circles joined by the lines that touch both. The menu bar draws the same shape (`MenuBarLabel.infinity`).
func infinity(half d: CGFloat, radius r: CGFloat) -> CGPath {
    let a = asin(r / d), p = CGMutablePath()
    p.move(to: .zero)
    p.addArc(center: CGPoint(x: d, y: 0), radius: r, startAngle: .pi / 2 + a, endAngle: -.pi / 2 - a, clockwise: true)
    p.addArc(center: CGPoint(x: -d, y: 0), radius: r, startAngle: .pi / 2 - a, endAngle: .pi * 1.5 + a, clockwise: false)
    p.closeSubpath()
    return p
}
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext
    cg.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    let shade = NSGradient(colors: [c(0x2B2937), c(0x141318)])!
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.3); sh.shadowBlurRadius = 24; sh.shadowOffset = NSSize(width: 0, height: -10); sh.set()
    c(0x1B1A22).setFill(); plate.fill(); NSGraphicsContext.restoreGraphicsState()
    shade.draw(in: plate, angle: -90)
    // Smallest sizes: a larger, plain loop, so its holes stay open.
    let small = px <= 32, d: CGFloat = small ? 194 : 176, r: CGFloat = small ? 138 : 122, w: CGFloat = small ? 84 : 82
    let ink = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(0x8259F0).cgColor, c(0x2AA5E8).cgColor] as CFArray, locations: nil)!
    func paint(_ path: CGPath, cap: CGLineCap) {
        cg.saveGState(); cg.translateBy(x: 512, y: 512)
        cg.addPath(path.copy(strokingWithWidth: w, lineCap: cap, lineJoin: .round, miterLimit: 1)); cg.clip()
        cg.drawLinearGradient(ink, start: CGPoint(x: -d - r, y: 0), end: CGPoint(x: d + r, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        cg.restoreGState()
    }
    paint(infinity(half: d, radius: r), cap: .round)
    if !small {
        // The rising line passes over the other: a gap in the plate's own shade, then the line again.
        let a = asin(r / d), over = CGMutablePath(), reach: CGFloat = 66
        over.move(to: CGPoint(x: -reach * cos(a), y: -reach * sin(a))); over.addLine(to: CGPoint(x: reach * cos(a), y: reach * sin(a)))
        NSGraphicsContext.saveGraphicsState()
        var place = CGAffineTransform(translationX: 512, y: 512)
        cg.addPath(over.copy(strokingWithWidth: w + 40, lineCap: .butt, lineJoin: .round, miterLimit: 1).copy(using: &place)!); cg.clip()
        shade.draw(in: plate, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        // Longer than the gap, so no edge shows where the two meet.
        let line = CGMutablePath(), l = sqrt(d * d - r * r)
        line.move(to: CGPoint(x: -l * cos(a), y: -l * sin(a))); line.addLine(to: CGPoint(x: l * cos(a), y: l * sin(a)))
        paint(line, cap: .butt)
    }
    c(0xFFFFFF, 0.12).setStroke(); let edge = NSBezierPath(roundedRect: NSRect(x: 103, y: 103, width: 818, height: 818), xRadius: 183, yRadius: 183); edge.lineWidth = 6; edge.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] { try! draw(s).write(to: dir.appending(path: "icon_\(s)x\(s).png")); try! draw(s * 2).write(to: dir.appending(path: "icon_\(s)x\(s)@2x.png")) }
