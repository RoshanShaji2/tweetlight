// One note you can write in from the island. It saves as you type.

import SwiftUI

final class NoteFeature: Feature {
    @Published var text: String {
        didSet { UserDefaults.standard.set(text, forKey: "quickNote") }
    }

    init() {
        text = UserDefaults.standard.string(forKey: "quickNote") ?? ""
        super.init(id: "note", name: "Quick Note", icon: "square.and.pencil",
                   summary: "One note that’s always there. Saves as you type", tint: .yellow, onByDefault: false)
    }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(NotePage(feature: self))
    }
}

struct NotePage: View {
    @ObservedObject var feature: NoteFeature
    @Environment(\.ink) private var ink

    var body: some View {
        TextEditor(text: $feature.text)
            .font(.system(size: 13))
            .foregroundColor(ink)
            .scrollContentBackground(.hidden)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ink.opacity(0.12)))
            .accessibilityLabel("Quick note")
    }
}
