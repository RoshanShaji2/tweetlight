// Pick any colour on the screen. Its hex code goes to the clipboard.

import AppKit
import SwiftUI

final class ColorFeature: Feature {
    @Published private(set) var colors: [RGB] = []
    @Published private(set) var copied = ""

    private var sampler: NSColorSampler?

    init() {
        super.init(id: "color", name: "Colour Picker", icon: "eyedropper",
                   summary: "Pick any colour on screen and copy its hex code", tint: .purple, onByDefault: false)
        if let saved = UserDefaults.standard.data(forKey: "pickedColors"),
           let decoded = try? JSONDecoder().decode([RGB].self, from: saved) {
            colors = decoded
        }
    }

    override func islandOpened() { copied = "" }

    override func page() -> AnyView {
        AnyView(ColorPage(feature: self))
    }

    func pick() {
        let picker = NSColorSampler()
        sampler = picker
        picker.show { [weak self] color in
            guard let color else { return }
            let value = RGB(Color(nsColor: color))
            Task { @MainActor in self?.add(value) }
        }
    }

    func copy(_ color: RGB) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(color.hex, forType: .string)
        copied = color.hex
    }

    private func add(_ color: RGB) {
        colors = Array(([color] + colors.filter { $0.hex != color.hex }).prefix(8))
        if let encoded = try? JSONEncoder().encode(colors) {
            UserDefaults.standard.set(encoded, forKey: "pickedColors")
        }
        copy(color)
        showPeek(Peek(title: color.hex, subtitle: "Copied"))
    }
}

extension RGB {
    var hex: String {
        func part(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(red), part(green), part(blue))
    }
}

struct ColorPage: View {
    @ObservedObject var feature: ColorFeature
    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PillButton(title: "Pick a Colour", filled: true) { feature.pick() }.frame(width: 120)
                Text(feature.copied.isEmpty ? "The hex code is copied for you." : "Copied \(feature.copied)")
                    .font(.system(size: 12))
                    .opacity(0.8)
            }
            HStack(spacing: 10) {
                ForEach(feature.colors, id: \.hex) { color in
                    Button {
                        feature.copy(color)
                    } label: {
                        Circle().fill(color.color)
                            .overlay(Circle().strokeBorder(ink.opacity(0.35), lineWidth: 1))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(IslandButtonStyle())
                    .help(color.hex)
                    .accessibilityLabel("Copy \(color.hex)")
                }
            }
        }
    }
}
