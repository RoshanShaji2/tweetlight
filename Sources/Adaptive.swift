// Layout helpers that let Settings fit any window size instead of being cut off.

import SwiftUI

// Lays its views out in rows, starting a new row when one runs out of room.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        var widest: CGFloat = 0, biggest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            biggest = max(biggest, size.width)
            if x > 0, x + size.width > limit {
                x = 0
                y += row + spacing
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, max(limit, biggest)), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += row + spacing
                row = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

// A row of pill buttons that wraps onto more lines in a narrow window.
struct ChipPicker<Value: Hashable>: View {
    var options: [Value]
    @Binding var selection: Value
    var title: (Value) -> String

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(options, id: \.self) { option in
                chip(option)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func chip(_ option: Value) -> some View {
        let isOn = option == selection
        return Button {
            selection = option
        } label: {
            Text(title(option))
                .fontWeight(isOn ? .semibold : .regular)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background(Capsule().fill(isOn ? Color.accentColor : Color.primary.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// Shows side-by-side choices when they fit, and a pop-up menu when they don't.
struct FitPicker<Value: Hashable, Options: View>: View {
    var title: String
    @Binding var selection: Value
    var showsLabel = true
    @ViewBuilder var options: () -> Options

    var body: some View {
        if showsLabel {
            LabeledContent(title) { choices }
        } else {
            choices
        }
    }

    private var choices: some View {
        ViewThatFits(in: .horizontal) {
            Picker(title, selection: $selection, content: options)
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            Picker(title, selection: $selection, content: options)
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
        }
    }
}
