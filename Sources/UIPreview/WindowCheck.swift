import AppKit
import MonitorUI
import SwiftUI

/// `UIPreview --window`: the menu bar window must follow its content when it grows and when it shrinks, with its top edge fixed.
@MainActor enum WindowCheck {
    @Observable final class Content { var height: CGFloat = 600 }
    private struct Root: View {
        var content: Content
        var body: some View { Color.gray.frame(width: 372, height: content.height).fitsMenuBarWindow(appearance: nil) }
    }
    static func run() -> Bool {
        let content = Content()
        let window = NSWindow(contentRect: .init(x: 100, y: 100, width: 372, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: Root(content: content))
        host.sizingOptions = []   // the worst case: nothing else resizes the window
        window.contentView = host
        window.orderBack(nil)
        let top = window.frame.maxY
        var ok = true
        for h: CGFloat in [600, 240, 520, 300] {
            content.height = h
            RunLoop.main.run(until: .now + 0.4)
            let good = abs(window.frame.height - h) < 1 && abs(window.frame.maxY - top) < 1
            print("content \(Int(h)) window \(Int(window.frame.height)) top \(good ? "fixed" : "moved")")
            ok = ok && good
        }
        window.close()
        return ok
    }
}
