// The built-in themes. Add your own here, or save one from Settings > Themes.

import Foundation

struct Theme: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var look: Look

    static let builtIn: [Theme] = [
        Theme(id: "classic", name: "Island", look: Look()),
        Theme(id: "aurora", name: "Aurora", look: Look(
            background: .gradient, color1: RGB(0.02, 0.25, 0.30), color2: RGB(0.28, 0.15, 0.52),
            animated: true, accent: RGB(0.50, 0.96, 0.78), font: .rounded, corner: 42)),
        Theme(id: "sunset", name: "Sunset", look: Look(
            background: .gradient, color1: RGB(0.42, 0.08, 0.28), color2: RGB(0.62, 0.24, 0.08),
            animated: true, accent: RGB(1.00, 0.88, 0.50), font: .rounded, corner: 42)),
        Theme(id: "glass", name: "Glass", look: Look(
            background: .glass, photoDarken: 0.25, accent: RGB(0.55, 0.85, 1.00),
            font: .rounded, corner: 42)),
        Theme(id: "neon", name: "Neon", look: Look(
            background: .color, color1: RGB(0.05, 0.03, 0.11),
            accent: RGB(1.00, 0.38, 0.78), font: .rounded, outline: 0.9, corner: 40)),
        Theme(id: "terminal", name: "Terminal", look: Look(
            background: .color, color1: RGB(0.02, 0.05, 0.03),
            accent: RGB(0.35, 1.00, 0.48), font: .mono, outline: 0.5, corner: 18)),
        Theme(id: "paper", name: "Paper", look: Look(
            background: .color, color1: RGB(0.96, 0.96, 0.95),
            accent: RGB(0.72, 0.15, 0.08), font: .serif, corner: 32)),
        Theme(id: "ocean", name: "Ocean", look: Look(
            background: .gradient, color1: RGB(0.01, 0.16, 0.30), color2: RGB(0.02, 0.38, 0.46),
            accent: RGB(0.55, 0.92, 1.00))),
        Theme(id: "forest", name: "Forest", look: Look(
            background: .gradient, color1: RGB(0.02, 0.22, 0.20), color2: RGB(0.14, 0.38, 0.20),
            accent: RGB(0.80, 0.95, 0.45))),
        Theme(id: "ember", name: "Ember", look: Look(
            background: .gradient, color1: RGB(0.30, 0.04, 0.08), color2: RGB(0.60, 0.22, 0.06),
            accent: RGB(1.00, 0.80, 0.40))),
        Theme(id: "dusk", name: "Dusk", look: Look(
            background: .gradient, color1: RGB(0.10, 0.16, 0.38), color2: RGB(0.45, 0.16, 0.46),
            accent: RGB(1.00, 0.76, 0.60))),
        Theme(id: "peach", name: "Peach", look: Look(
            background: .gradient, color1: RGB(1.00, 0.84, 0.72), color2: RGB(0.99, 0.70, 0.70),
            accent: RGB(0.58, 0.08, 0.22), font: .rounded, corner: 42)),
        Theme(id: "mint", name: "Mint", look: Look(
            background: .gradient, color1: RGB(0.78, 0.95, 0.86), color2: RGB(0.62, 0.86, 0.93),
            accent: RGB(0.00, 0.34, 0.34), font: .rounded, corner: 42))
    ]

    // Inspired by cars in general. No badges, brand names or brand stripes.
    static let cars: [Theme] = [
        Theme(id: "car-track", name: "Track Day", look: Look(
            background: .gradient, color1: RGB(0.07, 0.08, 0.10), color2: RGB(0.14, 0.16, 0.20), angle: 90,
            accent: RGB(1.00, 0.42, 0.36), corner: 34, trim: .stripes, player: .stereo, volumeStyle: .ring)),
        Theme(id: "car-redline", name: "Redline", look: Look(
            background: .gradient, color1: RGB(0.16, 0.02, 0.03), color2: RGB(0.42, 0.04, 0.06), angle: 20,
            accent: RGB(1.00, 0.84, 0.36), font: .rounded, corner: 40, trim: .gauge, player: .stereo, volumeStyle: .needle)),
        Theme(id: "car-carbon", name: "Carbon", look: Look(
            background: .color, color1: RGB(0.07, 0.07, 0.08),
            accent: RGB(0.96, 0.97, 1.00), corner: 34, trim: .carbon, player: .stereo, volumeStyle: .metal)),
        Theme(id: "car-night", name: "Night Drive", look: Look(
            background: .gradient, color1: RGB(0.03, 0.04, 0.09), color2: RGB(0.09, 0.07, 0.20), angle: 90,
            accent: RGB(0.50, 0.78, 1.00), font: .rounded, corner: 42, trim: .strip, volumeStyle: .arc)),
        Theme(id: "car-sky", name: "Night Sky", look: Look(
            background: .gradient, color1: RGB(0.05, 0.03, 0.11), color2: RGB(0.13, 0.06, 0.17), angle: 60,
            accent: RGB(0.94, 0.82, 0.62), font: .serif, corner: 42, trim: .stars, player: .vinyl, volumeStyle: .metal)),
        Theme(id: "car-walnut", name: "Walnut", look: Look(
            background: .gradient, color1: RGB(0.17, 0.09, 0.05), color2: RGB(0.33, 0.19, 0.11), angle: 15,
            accent: RGB(0.95, 0.80, 0.52), font: .serif, trim: .wood, player: .vinyl, volumeStyle: .vintage)),
        Theme(id: "car-green", name: "Racing Green", look: Look(
            background: .gradient, color1: RGB(0.01, 0.14, 0.09), color2: RGB(0.03, 0.25, 0.16), angle: 30,
            accent: RGB(0.96, 0.90, 0.70), font: .serif, corner: 34, trim: .stripes, player: .cassette, volumeStyle: .amp)),
        Theme(id: "car-electric", name: "Electric", look: Look(
            background: .gradient, color1: RGB(0.94, 0.96, 0.98), color2: RGB(0.80, 0.87, 0.94), angle: 90,
            accent: RGB(0.00, 0.28, 0.72), corner: 44, trim: .strip, volumeStyle: .slider))
    ]

    // Old music gear. Each one changes the Music page too.
    static let music: [Theme] = [
        Theme(id: "music-tape", name: "Tape Deck", look: Look(
            background: .gradient, color1: RGB(0.20, 0.11, 0.09), color2: RGB(0.34, 0.15, 0.09), angle: 90,
            accent: RGB(1.00, 0.64, 0.30), font: .rounded, corner: 34, player: .cassette, volumeStyle: .fader)),
        Theme(id: "music-hifi", name: "Hi-Fi", look: Look(
            background: .gradient, color1: RGB(0.11, 0.09, 0.08), color2: RGB(0.22, 0.15, 0.11), angle: 15,
            accent: RGB(0.93, 0.79, 0.55), font: .serif, trim: .wood, player: .vinyl, volumeStyle: .metal)),
        Theme(id: "music-stereo", name: "Amber Stereo", look: Look(
            background: .color, color1: RGB(0.05, 0.05, 0.06),
            accent: RGB(1.00, 0.66, 0.22), font: .mono, corner: 28, player: .stereo, volumeStyle: .steps))
    ]
    static var all: [Theme] { builtIn + cars + music }
}
