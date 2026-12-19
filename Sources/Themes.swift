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
}
