import AppKit
import SwiftUI

/// Menu bar item: a gauge of the tightest limit, plus a figure when wanted. By default both show what is left, like a battery.
public struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        let limit = model.headline, choice = model.settings.menuBarValue
        HStack(spacing: 4) {
            Image(nsImage: Self.icon(percent: limit.map { choice == .used ? $0.percent : $0.remainingPercent }))
            if let limit, choice != .hidden {
                Text(choice == .used ? Format.percent(limit.percent) : "\(Format.percent(limit.remainingPercent)) livre").monospacedDigit()
            }
        }
        .accessibilityLabel(limit.map { "ClaudeMonitor, \(Format.percent($0.remainingPercent)) disponível, limite: \($0.title.lowercased())" } ?? "ClaudeMonitor")
    }

    /// Template image, so macOS colors it for light, dark and tinted menu bars.
    static func icon(percent: Double?) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let c = NSPoint(x: 9, y: 9), r: CGFloat = 6.4, start: CGFloat = 220, sweep: CGFloat = 260
            func arc(_ fraction: CGFloat, alpha: CGFloat) {
                let p = NSBezierPath()
                p.appendArc(withCenter: c, radius: r, startAngle: start, endAngle: start - sweep * fraction, clockwise: true)
                p.lineWidth = 2.2
                p.lineCapStyle = .round
                NSColor.black.withAlphaComponent(alpha).setStroke()
                p.stroke()
            }
            arc(1, alpha: percent == nil ? 1 : 0.35)
            if let percent, percent > 0 { arc(max(0.02, min(1, percent / 100)), alpha: 1) }
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 1.6, y: c.y - 1.6, width: 3.2, height: 3.2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
