// A short to-do list you can type into from the island.

import SwiftUI

struct ToDo: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var text: String
    var done = false
}

final class ToDoFeature: Feature {
    @Published private(set) var items: [ToDo] = [] {
        didSet {
            if let encoded = try? JSONEncoder().encode(items) {
                UserDefaults.standard.set(encoded, forKey: "todos")
            }
        }
    }

    init() {
        super.init(id: "todo", name: "To-do", icon: "checklist",
                   summary: "A quick list you can type into from the notch", tint: .teal)
        if let saved = UserDefaults.standard.data(forKey: "todos"),
           let decoded = try? JSONDecoder().decode([ToDo].self, from: saved) {
            items = decoded
        }
    }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(ToDoPage(feature: self))
    }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { items.insert(ToDo(text: trimmed), at: 0) }
    }

    // Done tasks move to the bottom.
    func toggle(_ item: ToDo) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var next = items
        var changed = next.remove(at: index)
        changed.done.toggle()
        if changed.done { next.append(changed) } else { next.insert(changed, at: 0) }
        items = next
    }

    func clearDone() { items = items.filter { !$0.done } }
}

struct ToDoPage: View {
    @ObservedObject var feature: ToDoFeature
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IslandField(prompt: "Add a task, then press Return", text: $draft) {
                    feature.add(draft)
                    draft = ""
                }
                if feature.items.contains(where: { $0.done }) {
                    PillButton(title: "Clear Done") { feature.clearDone() }.frame(width: 96)
                }
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(feature.items) { item in
                        row(item)
                    }
                }
            }
        }
    }

    private func row(_ item: ToDo) -> some View {
        Button {
            feature.toggle(item)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                Text(item.text)
                    .font(.system(size: 13))
                    .strikethrough(item.done)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 24)
            .opacity(item.done ? 0.6 : 1)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(item.text)
        .accessibilityValue(item.done ? "Done" : "Not done")
    }
}
