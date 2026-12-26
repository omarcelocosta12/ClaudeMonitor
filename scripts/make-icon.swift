// Draws the app icon: swift scripts/make-icon.swift <output.iconset>
import AppKit
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func c(_ h: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.3); sh.shadowBlurRadius = 24; sh.shadowOffset = NSSize(width: 0, height: -10); sh.set()
    c(0x1B1A22).setFill(); plate.fill(); NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [c(0x2B2937), c(0x141318)])!.draw(in: plate, angle: -90)
    let center = NSPoint(x: 512, y: 512)
    func arc(_ r: CGFloat, _ from: CGFloat, _ to: CGFloat, _ w: CGFloat, _ color: NSColor) { let p = NSBezierPath(); p.appendArc(withCenter: center, radius: r, startAngle: from, endAngle: to, clockwise: true); p.lineWidth = w; p.lineCapStyle = .round; color.setStroke(); p.stroke() }
    arc(250, 220, -40, 76, c(0xFFFFFF, 0.10))
    // Violet to blue along the filled part, in short overlapping steps.
    let n = 90, a = c(0x8259F0), b = c(0x2AA5E8)
    for i in 0..<n { let f = CGFloat(i) / CGFloat(n - 1), s = 220 - 180 * f; arc(250, s, s - 1.2, 76, a.blended(withFraction: f, of: b)!) }
    c(0xF4F4F7).setFill(); NSBezierPath(ovalIn: NSRect(x: 452, y: 452, width: 120, height: 120)).fill()
    c(0xFFFFFF, 0.12).setStroke(); let edge = NSBezierPath(roundedRect: NSRect(x: 103, y: 103, width: 818, height: 818), xRadius: 183, yRadius: 183); edge.lineWidth = 6; edge.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] { try! draw(s).write(to: dir.appending(path: "icon_\(s)x\(s).png")); try! draw(s * 2).write(to: dir.appending(path: "icon_\(s)x\(s)@2x.png")) }
