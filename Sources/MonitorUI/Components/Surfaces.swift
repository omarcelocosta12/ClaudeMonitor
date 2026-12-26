import MonitorCore
import SwiftUI

/// Charcoal card with a light top edge, the one surface used for grouping.
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.Space.m
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [Theme.edgeTop, Theme.edgeBottom], startPoint: .top, endPoint: .bottom)))
    }
    private var shape: RoundedRectangle { .init(cornerRadius: Theme.cardRadius, style: .continuous) }
}

/// Graphite backdrop with a trace of violet at the top. Lets the window material through.
struct Backdrop: View {
    var opacity = 0.82
    var body: some View {
        LinearGradient(colors: [Theme.windowTop, Theme.window], startPoint: .top, endPoint: .center)
            .overlay(alignment: .top) {
                RadialGradient(colors: [Theme.violet.opacity(0.13), Theme.violet.opacity(0.04), .clear], center: .topLeading, startRadius: 0, endRadius: 420)
            }
            .opacity(opacity)
            .ignoresSafeArea()
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

/// The app's own mark: an open gauge arc.
struct AppMark: View {
    var size: CGFloat = 26
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
            .fill(LinearGradient(colors: [Color(light: 0x7B4FF0, dark: 0x7B4FF0), Color(light: 0x2E7FD6, dark: 0x2E7FD6)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Circle().trim(from: 0, to: 0.72)
                    .stroke(.white, style: StrokeStyle(lineWidth: size * 0.115, lineCap: .round))
                    .rotationEffect(.degrees(140)).padding(size * 0.25)
                Circle().fill(.white).frame(width: size * 0.13)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration) }
    private struct Inner: View {
        let configuration: Configuration
        @ViewState private var hovering = false
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? Theme.text : Theme.secondary)
                .frame(width: 28, height: 28)
                .background(hovering && isEnabled ? Theme.controlHover : .clear, in: .rect(cornerRadius: 8, style: .continuous))
                .contentShape(.rect(cornerRadius: 8))
                .opacity(configuration.isPressed ? 0.6 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, prominent: prominent) }
    private struct Inner: View {
        let configuration: Configuration
        let prominent: Bool
        @ViewState private var hovering = false
        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(prominent ? .white : Theme.text)
                .padding(.horizontal, 11).frame(height: 26)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    if prominent { shape.fill(Theme.accentFill).brightness(hovering ? 0.06 : 0) }
                    else { shape.fill(hovering ? Theme.controlHover : Theme.control) }
                }
                .contentShape(.rect(cornerRadius: 8))
                .opacity(configuration.isPressed ? 0.7 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct PeriodPicker: View {
    @Binding var selection: Period
    var options: [Period] = [.day, .week, .month]
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { p in
                Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { selection = p } } label: {
                    Text(p.short)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selection == p ? Theme.text : Theme.secondary)
                        .padding(.horizontal, 9).frame(height: 20)
                        .background {
                            if selection == p {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.controlHover)
                                    .matchedGeometryEffect(id: "sel", in: ns)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(p.long)
                .accessibilityAddTraits(selection == p ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.control, in: .rect(cornerRadius: 8, style: .continuous))
    }
}
