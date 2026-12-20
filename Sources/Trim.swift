// Details drawn over the background: the touches that make a car theme.
// All of them are original drawings, with no car maker's badge or stripes.

import SwiftUI

enum Trim: String, Codable, CaseIterable {
    case none, stripes, carbon, gauge, strip, stars, wood

    var title: String {
        switch self {
        case .none: return "None"
        case .stripes: return "Racing stripes"
        case .carbon: return "Carbon fibre"
        case .gauge: return "Rev counter"
        case .strip: return "Cabin light strip"
        case .stars: return "Starry roof"
        case .wood: return "Wood grain"
        }
    }
}

struct TrimLayer: View {
    var look: Look
    var moves: Bool

    private var size: CGFloat { CGFloat(look.trimSize) }

    var body: some View {
        switch look.trim {
        case .none: EmptyView()
        case .stripes: StripesTrim(color: look.trimTint, strength: look.trimStrength, scale: size)
        case .carbon: CarbonTrim(color: look.trimUsesAccent ? .white : look.trimColor.color,
                                 strength: look.trimStrength, scale: size)
        case .gauge: GaugeTrim(ink: look.trimUsesAccent ? look.ink : look.trimColor.color, red: look.needleColor.color,
                                strength: look.trimStrength, scale: size, moves: moves)
        case .strip: StripTrim(color: look.trimTint, strength: look.trimStrength, scale: size)
        case .stars: StarsTrim(color: look.trimUsesAccent ? .white : look.trimColor.color,
                               strength: look.trimStrength, scale: look.trimSize,
                               speed: look.motionSpeed, moves: moves)
        case .wood: WoodTrim(strength: look.trimStrength, scale: look.trimSize)
        }
    }
}

// The closed island is too low for details along the edge.
private func isTall(_ size: CGSize) -> Bool { size.height > 50 }

private struct StripesTrim: View {
    var color: Color
    var strength: Double
    var scale: CGFloat

    var body: some View {
        Canvas { context, size in
            guard isTall(size) else { return }
            let lean = size.height * 0.5
            let bands: [(left: CGFloat, width: CGFloat)] = [
                (0.36, 0.055 * scale), (0.36 + 0.055 * scale + 0.017, 0.016 * scale)
            ]
            for band in bands {
                let x = size.width * band.left
                let width = size.width * band.width
                var path = Path()
                path.move(to: CGPoint(x: x + lean, y: 0))
                path.addLine(to: CGPoint(x: x + lean + width, y: 0))
                path.addLine(to: CGPoint(x: x + width, y: size.height))
                path.addLine(to: CGPoint(x: x, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(color.opacity(min(0.18 * strength, 1))))
            }
        }
    }
}

private struct CarbonTrim: View {
    var color: Color
    var strength: Double
    var scale: CGFloat

    var body: some View {
        Canvas { context, size in
            let cell = max(5 * scale, 2.5)
            var light = Path()
            var dark = Path()
            for row in 0..<Int(size.height / cell) + 1 {
                for column in 0..<Int(size.width / cell) + 1 {
                    let tile = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell,
                                      width: cell - 0.6, height: cell - 0.6)
                    if (row + column) % 4 < 2 { light.addRect(tile) } else { dark.addRect(tile) }
                }
            }
            context.fill(light, with: .color(color.opacity(min(0.075 * strength, 1))))
            context.fill(dark, with: .color(color.opacity(min(0.015 * strength, 1))))
        }
    }
}

// Ticks along the bottom that light up from left to right when the island opens.
private struct GaugeTrim: View {
    var ink: Color
    var red: Color
    var strength: Double
    var scale: CGFloat
    var moves: Bool
    @State private var lit: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GaugeTicks(lit: lit, ink: ink, red: red, strength: strength, scale: scale)
            .onAppear {
                if moves && !reduceMotion {
                    withAnimation(.easeOut(duration: 0.9).delay(0.1)) { lit = 1 }
                } else {
                    lit = 1
                }
            }
    }
}

private struct GaugeTicks: View, Animatable {
    var lit: Double         // 0 to 1
    var ink: Color
    var red: Color
    var strength: Double
    var scale: CGFloat

    var animatableData: Double {
        get { lit }
        set { lit = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard isTall(size) else { return }
            let inset = min(48, size.width * 0.16)
            let count = size.width > 300 ? 48 : 18
            let step = (size.width - inset * 2) / CGFloat(count)
            for index in 0...count {
                let place = Double(index) / Double(count)
                let isLong = index % 6 == 0
                let height: CGFloat = (isLong ? 10 : 6) * scale
                let tick = CGRect(x: inset + CGFloat(index) * step - 0.8, y: size.height - 6 - height,
                                  width: 1.6, height: height)
                let color = place > 0.8 ? red : ink
                let light = place <= lit ? (isLong ? 0.9 : 0.6) : 0.15
                context.fill(Path(roundedRect: tick, cornerRadius: 0.8), with: .color(color.opacity(min(light * strength, 1))))
            }
        }
    }
}

private struct StripTrim: View {
    var color: Color
    var strength: Double
    var scale: CGFloat

    var body: some View {
        GeometryReader { proxy in
            if isTall(proxy.size) {
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [color.opacity(0), color.opacity(min(0.32 * strength, 1))],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: min(70, proxy.size.height * 0.5))
                    Capsule().fill(color)
                        .frame(height: 2.5 * scale)
                        .shadow(color: color, radius: 6)
                        .padding(.horizontal, min(52, proxy.size.width * 0.18))
                        .padding(.bottom, 7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

private struct StarsTrim: View {
    var color: Color
    var strength: Double
    var scale: Double
    var speed: Double
    var moves: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Star {
        var x: Double
        var y: Double
        var radius: Double
        var glow: Double
        var pace: Double
    }

    // The same sky every time.
    private static let sky: [Star] = {
        var seed: UInt64 = 7
        func next() -> Double {
            seed = (seed * 16807) % 2_147_483_647
            return Double(seed) / 2_147_483_647
        }
        return (0..<80).map { _ in
            Star(x: next(), y: next(), radius: 0.5 + next() * 0.8, glow: 0.2 + next() * 0.5, pace: 0.4 + next())
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15, paused: !moves || reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate * speed
            Canvas { context, size in
                // Fewer stars on the small theme cards.
                let width = Double(size.width)
                let height = Double(size.height)
                let count = width > 300 ? StarsTrim.sky.count : 26
                for star in StarsTrim.sky.prefix(count) {
                    let twinkle = 0.75 + 0.25 * sin(time * star.pace + star.x * 20)
                    let radius = star.radius * scale
                    let dot = CGRect(x: star.x * width - radius, y: star.y * height - radius,
                                     width: radius * 2, height: radius * 2)
                    let light = min(star.glow * twinkle * strength, 1)
                    context.fill(Path(ellipseIn: dot), with: .color(color.opacity(light)))
                }
            }
        }
    }
}

private struct WoodTrim: View {
    var strength: Double
    var scale: Double

    var body: some View {
        Canvas { context, size in
            let lines = max(Int(Double(size.height) / (9 * scale)), 3)
            for line in 0...lines {
                let order = Double(line)
                let base = Double(size.height) * order / Double(lines)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: grain(0, order: order, base: base)))
                for x in stride(from: 8.0, through: Double(size.width) + 8, by: 8) {
                    path.addLine(to: CGPoint(x: x, y: grain(x, order: order, base: base)))
                }
                let color = line % 2 == 0 ? Color.black.opacity(min(0.22 * strength, 1))
                    : Color.white.opacity(min(0.05 * strength, 1))
                context.stroke(path, with: .color(color), lineWidth: line % 3 == 0 ? 2.2 : 1.2)
            }
        }
    }

    private func grain(_ x: Double, order: Double, base: Double) -> Double {
        let slow = sin(x * 0.011 + order * 0.55) * 6
        let quick = sin(x * 0.034 + order * 1.3) * 1.6
        return base + slow + quick
    }
}
