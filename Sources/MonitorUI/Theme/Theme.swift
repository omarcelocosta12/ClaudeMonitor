import AppKit
import MonitorCore
import SwiftUI

/// SDK 27 turns `@State` into a macro whose plugin ships only with full Xcode. The property wrapper
/// behind it is unchanged; this alias reaches it from the Command Line Tools.
typealias ViewState = SwiftUI.State

extension Color {
    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                           blue: Double(hex & 0xFF) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

enum Theme {
    // Surfaces: graphite window, charcoal cards, one step lighter for controls.
    static let window = Color(light: 0xF3F3F6, dark: 0x131316)
    static let windowTop = Color(light: 0xFAFAFC, dark: 0x1D1C24)
    static let card = Color(light: 0xFFFFFF, dark: 0x1F1F25, lightAlpha: 0.86, darkAlpha: 0.86)
    static let control = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.055, darkAlpha: 0.075)
    static let controlHover = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.13)
    static let hairline = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.085)
    static let edgeTop = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.9, darkAlpha: 0.14)
    static let edgeBottom = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.045)
    static let track = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.11, darkAlpha: 0.14)
    /// The user's own accent color, as macOS menus use it.
    static let selection = Color(nsColor: .selectedContentBackgroundColor)
    static let grid = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.07)

    // Text. All pass 4.5:1 on the card surface.
    static let text = Color(light: 0x1A1A1F, dark: 0xF4F4F7)
    static let secondary = Color(light: 0x5A5A66, dark: 0xA9A9B6)
    static let tertiary = Color(light: 0x6B6B78, dark: 0x8E8E9C)

    // Accents.
    static let violet = Color(light: 0x6D3FE0, dark: 0x8259F0)
    static let blue = Color(light: 0x0F84C4, dark: 0x2AA5E8)
    /// Blue for text. Passes 4.5:1 on the window in both modes.
    static let link = Color(light: 0x0A62C9, dark: 0x4DA3FF)
    static let accentFill = Color(light: 0x6D3FE0, dark: 0x6F47DC)

    // Status. Always paired with an icon or words.
    static let good = Color(light: 0x1E8E4E, dark: 0x3DC47E)
    static let warning = Color(light: 0xB36B00, dark: 0xF0AE3C)
    static let critical = Color(light: 0xC9302C, dark: 0xF2625C)

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }
    static let cardRadius: CGFloat = 14
    static let popoverWidth: CGFloat = 372
}

enum Severity {
    case normal, warning, critical

    init(percent: Double, warn: Double, critical: Double) {
        self = percent >= critical ? .critical : percent >= warn ? .warning : .normal
    }
    func tint(_ base: Color) -> Color {
        switch self { case .normal: base; case .warning: Theme.warning; case .critical: Theme.critical }
    }
    var symbol: String? {
        switch self { case .normal: nil; case .warning: "exclamationmark.triangle.fill"; case .critical: "exclamationmark.octagon.fill" }
    }
    var label: String? {
        switch self { case .normal: nil; case .warning: "Close to the limit"; case .critical: "Almost used up" }
    }
}

extension Font {
    static let menuTitle = Font.system(size: 14, weight: .semibold)
    static let cardTitle = Font.system(size: 13, weight: .semibold)
    static let body12 = Font.system(size: 12)
    static let caption11 = Font.system(size: 11)
    static let figure = Font.system(size: 17, weight: .semibold)
}
