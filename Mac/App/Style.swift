import SwiftUI

// The app's look in one place: black, white and glass; Didot only for the name and small capital labels; SF Pro
// for everything else. Nothing is filled grey, buttons are words. Change the look here, not in the screens.

enum Look {
    static func title(_ s: CGFloat) -> Font { .custom("Didot", size: s) }
    static let line = Color.white.opacity(0.14)
    static let dim = Color.white.opacity(0.55)
    static let label = Color.white.opacity(0.65)
    static let row: CGFloat = 28
    static let text = Font.system(size: 13)
    static let value = Font.system(size: 13, weight: .medium)
    static func number(_ s: CGFloat = 12) -> Font { .system(size: s).monospacedDigit() }
    static let panel = Animation.spring(response: 0.28, dampingFraction: 0.86)
    static let hover = Animation.easeOut(duration: 0.12)
}

/// A small label in Didot capitals, spaced out: the heads of groups and the names on tags.
struct Caps: View {
    var text: String
    var size: CGFloat = 12
    init(_ text: String, size: CGFloat = 12) { self.text = text; self.size = size }
    var body: some View {
        Text(text.uppercased()).font(Look.title(size)).tracking(size * 0.22).foregroundStyle(Look.label).lineLimit(1)
    }
}

extension View {
    /// Dark glass over the desk: the bar, the panels and the tags.
    func glass(radius: CGFloat = 14, shadow: Bool = true) -> some View {
        self
            .background {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                    Color.black.opacity(0.62)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Look.line, lineWidth: 1))
            .shadow(color: .black.opacity(shadow ? 0.5 : 0), radius: 24, y: 12)
    }
}

/// A switch as a row: the words, and a small capsule switch at the end (white with the knob on the right when on,
/// an outline when off). The whole row is the button.
struct MarkToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        MarkRow(on: configuration.isOn, label: configuration.label) {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { configuration.isOn.toggle() }
        }
    }
}

private struct MarkRow<Label: View>: View {
    var on: Bool
    var label: Label
    var toggle: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                label.font(Look.text).foregroundStyle(.white.opacity(on ? 1 : 0.9)).lineLimit(1)
                Spacer(minLength: 8)
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule(style: .circular).fill(Color.white.opacity(on ? 1 : 0))   // circular ends: continuous ones nick
                    Capsule(style: .circular).inset(by: 0.5).stroke(Color.white.opacity(on ? 0 : 0.45), lineWidth: 1)
                    Circle().fill(on ? Color.black : Color.white.opacity(0.8)).frame(width: 10, height: 10).padding(.horizontal, 3)
                }
                .frame(width: 28, height: 16)
            }
            .padding(.horizontal, 8)
            .frame(height: Look.row)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(hover && enabled ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.3)
        .onHover { h in withAnimation(Look.hover) { hover = h } }
    }
}

/// A row with a value: the words on the left, the value on the right; a click opens the choices.
struct ValueRow<V: Hashable>: View {
    var title: String
    @Binding var value: V
    var choices: [(V, String)]
    @State private var hover = false

    var body: some View {
        Menu {
            ForEach(choices, id: \.0) { c in
                Button { value = c.0 } label: { if c.0 == value { Label(c.1, systemImage: "checkmark") } else { Text(c.1) } }
            }
        } label: {
            HStack {
                Text(title).font(Look.text).foregroundStyle(.white.opacity(0.85))
                Spacer(minLength: 8)
                Text(choices.first { $0.0 == value }?.1 ?? "").font(Look.value).foregroundStyle(.white)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Look.dim)
            }
            .padding(.horizontal, 8)
            .frame(height: Look.row)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(hover ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { h in withAnimation(Look.hover) { hover = h } }
    }
}

/// A slider as a hairline with a small white knob, the value in heavy figures.
struct HairlineSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var text: String
    @State private var dragging = false

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(Look.text).foregroundStyle(.white.opacity(0.85)).frame(width: 64, alignment: .leading)
            GeometryReader { g in
                let f = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.22)).frame(height: 1)
                    Rectangle().fill(Color.white.opacity(0.85)).frame(width: max(0, g.size.width * f), height: 1)
                    Circle().fill(Color.white).frame(width: dragging ? 12 : 10, height: dragging ? 12 : 10)
                        .offset(x: g.size.width * f - (dragging ? 6 : 5))
                }
                .frame(height: g.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    dragging = true
                    let t = min(1, max(0, v.location.x / max(1, g.size.width)))
                    value = range.lowerBound + Double(t) * (range.upperBound - range.lowerBound)
                }.onEnded { _ in dragging = false })
            }
            .frame(height: Look.row)
            Text(text).font(Look.number()).foregroundStyle(.white.opacity(0.75)).frame(width: 40, alignment: .trailing)
        }
        .padding(.horizontal, 8)
    }
}

/// A button that is just words, underlined under the pointer.
struct WordButton: View {
    var title: String
    var weight: Font.Weight = .medium
    var destructive = false
    var action: () -> Void
    @State private var hover = false
    init(_ title: String, weight: Font.Weight = .medium, destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.weight = weight; self.destructive = destructive; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: weight))
                .foregroundStyle(destructive && hover ? Color(red: 1, green: 0.35, blue: 0.32) : .white)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white).frame(height: 1).offset(y: 3).opacity(hover ? 1 : 0) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Look.hover) { hover = h } }
    }
}

/// The one big action on a screen ("Begin"): words in a thin white outline.
struct OutlineButton: View {
    var title: String
    var action: () -> Void
    @State private var hover = false
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(hover ? Color.black : .white)
                .frame(minWidth: 120).frame(height: 40).padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(hover ? 1 : 0)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Look.hover) { hover = h } }
    }
}

/// Choices shown as themselves (fonts as "Aa", frames as little frames): one row that wraps.
struct SwatchRow<V: Hashable, Content: View>: View {
    var values: [V]
    @Binding var selected: V
    var size: CGSize = CGSize(width: 34, height: 28)
    @ViewBuilder var content: (V) -> Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.width, maximum: size.width), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(values, id: \.self) { v in
                Button { selected = v } label: {
                    content(v)
                        .frame(width: size.width, height: size.height)
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.white).frame(height: 1).opacity(v == selected ? 1 : 0) }
                        .opacity(v == selected ? 1 : 0.6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
    }
}
