import AppKit
import SwiftUI

extension View {
    /// Keeps the menu bar window as tall as its content. macOS grows that window but does not always shrink it, which left
    /// a strip of bare window above and below. SwiftUI keeps the view alive while the window is closed, so `onOpen` and `onClose`
    /// follow the window itself. Also gives the window's own material the app's appearance.
    public func fitsMenuBarWindow(appearance: NSAppearance?, onOpen: @escaping () -> Void = {}, onClose: @escaping () -> Void = {}) -> some View {
        fixedSize(horizontal: false, vertical: true).modifier(WindowFit(appearance: appearance, onOpen: onOpen, onClose: onClose))
    }
}

private struct WindowFit: ViewModifier {
    var appearance: NSAppearance?
    var onOpen: () -> Void
    var onClose: () -> Void
    @ViewState private var height: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .background(Resizer(height: height, appearance: appearance, onOpen: onOpen, onClose: onClose))
    }

    private struct Resizer: NSViewRepresentable {
        var height: CGFloat
        var appearance: NSAppearance?
        var onOpen: () -> Void
        var onClose: () -> Void
        func makeNSView(context: Context) -> Probe { Probe() }
        func updateNSView(_ view: Probe, context: Context) { view.wanted = height; view.look = appearance; view.onOpen = onOpen; view.onClose = onClose; view.fit() }
    }

    final class Probe: NSView {
        var wanted: CGFloat = 0
        var look: NSAppearance?
        var onOpen: () -> Void = {}
        var onClose: () -> Void = {}
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(fit), name: NSWindow.didResizeNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(opened), name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSWindow.didResignKeyNotification, object: window)
            if window.isKeyWindow { opened() } else { fit() }
        }
        @objc func opened() { fit(); onOpen() }
        @objc func closed() { onClose() }
        /// After the current layout pass, because a window cannot be resized in the middle of one.
        @objc func fit() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, let content = window.contentView, self.wanted > 0 else { return }
                window.appearance = self.look
                let extra = content.frame.height - self.wanted
                guard abs(extra) > 0.5 else { return }
                var f = window.frame
                f.origin.y += extra   // the top edge stays under the menu bar
                f.size.height -= extra
                window.setFrame(f, display: true)
            }
        }
    }
}
