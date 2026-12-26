// Joins PNGs side by side: swift scripts/sheet.swift out.png a.png b.png ...
import AppKit
let a = CommandLine.arguments, reps = a.dropFirst(2).compactMap { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: $0))) }
let k = 0.62, w = reps.reduce(0) { $0 + Int(Double($1.pixelsWide) * k) + 16 }, h = reps.map { Int(Double($0.pixelsHigh) * k) }.max()!
let o = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: o); NSGraphicsContext.current!.imageInterpolation = .high
var x = 0
for r in reps { let s = NSSize(width: Double(r.pixelsWide) * k, height: Double(r.pixelsHigh) * k); r.draw(in: NSRect(x: Double(x), y: Double(h) - s.height, width: s.width, height: s.height)); x += Int(s.width) + 16 }
try! o.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
