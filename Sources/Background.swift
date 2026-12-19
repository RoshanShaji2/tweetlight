// Draws the island background and picks a readable text colour for it.

import AppKit
import SwiftUI

struct IslandBackground: View {
    var look: Look
    var photo: NSImage?
    var moves = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            base
            if look.trim != .none {
                TrimLayer(trim: look.trim, ink: look.ink, accent: look.accent.color, moves: moves)
            }
        }
    }

    @ViewBuilder
    private var base: some View {
        switch look.background {
        case .black:
            Color.black
        case .color:
            look.color1.color
        case .gradient:
            if look.animated && moves && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                    movingGradient(at: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                gradient
            }
        case .photo:
            photoLayer
        case .glass:
            GlassLayer().overlay(Color.black.opacity(look.photoDarken))
        }
    }

    private func ends(_ degrees: Double) -> (start: UnitPoint, end: UnitPoint) {
        let radians = degrees * Double.pi / 180
        let x = cos(radians) / 2
        let y = sin(radians) / 2
        return (UnitPoint(x: 0.5 - x, y: 0.5 - y), UnitPoint(x: 0.5 + x, y: 0.5 + y))
    }

    private var gradient: some View {
        let points = ends(look.angle)
        return LinearGradient(colors: [look.color1.color, look.color2.color],
                              startPoint: points.start, endPoint: points.end)
    }

    // Two soft glows of the second colour drift over the first.
    private func movingGradient(at time: Double) -> some View {
        let first = UnitPoint(x: 0.5 + 0.45 * sin(time * 0.50), y: 0.5 + 0.5 * cos(time * 0.37))
        let second = UnitPoint(x: 0.5 + 0.45 * cos(time * 0.31), y: 0.5 + 0.5 * sin(time * 0.43))
        let glow = [look.color2.color, look.color2.color.opacity(0)]
        return ZStack {
            look.color1.color
            RadialGradient(colors: glow, center: first, startRadius: 0, endRadius: 230)
            RadialGradient(colors: glow, center: second, startRadius: 0, endRadius: 170)
        }
    }

    @ViewBuilder
    private var photoLayer: some View {
        if let photo {
            Color.black
                .overlay(alignment: look.photoSpot.alignment) {
                    Image(nsImage: photo)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: CGFloat(look.photoBlur), opaque: true)
                }
                .overlay(Color.black.opacity(look.photoDarken))
                .clipped()
        } else {
            Color.black
        }
    }
}

// Blurs whatever is behind the window.
struct GlassLayer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

extension Look {
    // Text colour that stays readable on this background.
    var ink: Color {
        switch textTone {
        case .white: return .white
        case .black: return .black
        case .auto: break
        }
        let brightness: Double
        switch background {
        case .black, .photo, .glass: return .white
        case .color: brightness = color1.luminance
        case .gradient: brightness = (color1.luminance + color2.luminance) / 2
        }
        // Above this point black text has more contrast than white text.
        return brightness > 0.18 ? .black : .white
    }

    // A dark accent would disappear on the black closed island.
    var accentOnBlack: Color {
        accent.luminance < 0.17 ? .white : accent.color
    }
}

// Lets any view read the current text and accent colour:
// @Environment(\.ink) private var ink
private struct InkKey: EnvironmentKey {
    static let defaultValue = Color.white
}

private struct AccentKey: EnvironmentKey {
    static let defaultValue = Color.orange
}

private struct OnAccentKey: EnvironmentKey {
    static let defaultValue = Color.black
}

extension EnvironmentValues {
    var ink: Color {
        get { self[InkKey.self] }
        set { self[InkKey.self] = newValue }
    }

    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }

    // Text on top of the accent colour.
    var onAccent: Color {
        get { self[OnAccentKey.self] }
        set { self[OnAccentKey.self] = newValue }
    }
}
