import AppKit
import MonitorCore
import SwiftUI

/// Menu bar item: the symbol of each chosen service with what is left of its week, or of its balance. A plain gauge when there is nothing to show.
public struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        let choice = model.settings.menuBarValue
        let items = choice == .hidden ? [] : model.menuBarProviders.compactMap { p -> (provider: Provider, text: String, spoken: String)? in
            // A balance has no used share, so it always shows what is left.
            let balances = model.snapshot.balances(of: p)
            if !balances.isEmpty { return (p, Format.balance(balances, short: true), "\(Format.balance(balances)) left") }
            guard let limit = model.snapshot.menuBarLimit(of: p) else { return nil }
            return (p, Format.percent(choice == .used ? limit.percent : limit.remainingPercent), "\(Format.percent(limit.remainingPercent)) left, \(limit.title.lowercased())")
        }
        Group {
            if items.isEmpty {
                Image(nsImage: Self.icon(percent: model.snapshot.menuBarLimit(of: .claude)?.remainingPercent))
            } else {
                Image(nsImage: Self.strip(items.map { ($0.provider.symbol, $0.text) }))
            }
        }
        .accessibilityLabel(items.isEmpty ? "Infinity Monitor" : "Infinity Monitor. " + items.map {
            "\($0.provider.title), \($0.spoken)"
        }.joined(separator: ". "))
    }

    /// One image, because macOS draws only the first image of a menu bar label.
    static func strip(_ items: [(symbol: String, text: String)]) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let parts = items.map { item in
            (icon: NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) ?? NSImage(),
             text: NSAttributedString(string: item.text, attributes: attributes))
        }
        let gap: CGFloat = 3, between: CGFloat = 9, height: CGFloat = 18
        let width = parts.reduce(0) { $0 + $1.icon.size.width + gap + $1.text.size().width } + between * CGFloat(max(0, parts.count - 1))
        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for p in parts {
                p.icon.draw(in: NSRect(x: x, y: (height - p.icon.size.height) / 2, width: p.icon.size.width, height: p.icon.size.height))
                x += p.icon.size.width + gap
                let size = p.text.size()
                p.text.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
                x += size.width + between
            }
            return true
        }
        image.isTemplate = true
        return image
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
