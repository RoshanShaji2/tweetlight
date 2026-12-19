// A small example to copy. It counts, and shows the number while the island is closed.
//
// 1. Copy this file and rename the two types.
// 2. Change id, name and icon. The id must be unique.
// 3. Add it to the list in AllFeatures.swift.
// 4. Run: bash build.sh

import SwiftUI

final class CounterFeature: Feature {
    @Published var count = 0 {
        didSet { compact = count > 0 ? CompactItem(icon: icon, text: "\(count)") : nil }
    }

    init() {
        super.init(id: "counter", name: "Counter", icon: "number",
                   summary: "A small example for writing your own feature", tint: .gray, onByDefault: false)
    }

    override func page() -> AnyView {
        AnyView(CounterPage(feature: self))
    }
}

struct CounterPage: View {
    @ObservedObject var feature: CounterFeature

    var body: some View {
        HStack(spacing: 16) {
            Text("\(feature.count)")
                .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
            Spacer()
            PillButton(title: "Add 1") { feature.count += 1 }.frame(width: 96)
            PillButton(title: "Reset") { feature.count = 0 }.frame(width: 96)
        }
    }
}
