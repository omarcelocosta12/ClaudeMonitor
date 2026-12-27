import AppKit
import SwiftUI

extension View {
    /// Keeps the menu bar window as tall as its content. macOS grows that window but does not always shrink it, which left
    /// a strip of bare window above and below. Also gives the window's own material the app's appearance.
    public func fitsMenuBarWindow(appearance: NSAppearance?) -> some View {
        fixedSize(horizontal: false, vertical: true).modifier(WindowFit(appearance: appearance))
    }
}

private struct WindowFit: ViewModifier {
    var appearance: NSAppearance?
    @ViewState private var height: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .background(Resizer(height: height, appearance: appearance))
    }

    private struct Resizer: NSViewRepresentable {
        var height: CGFloat
        var appearance: NSAppearance?
        func makeNSView(context: Context) -> Probe { Probe() }
        func updateNSView(_ view: Probe, context: Context) { view.wanted = height; view.look = appearance; view.fit() }
    }

    final class Probe: NSView {
        var wanted: CGFloat = 0
        var look: NSAppearance?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(fit), name: NSWindow.didResizeNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(fit), name: NSWindow.didBecomeKeyNotification, object: window)
            fit()
        }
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
