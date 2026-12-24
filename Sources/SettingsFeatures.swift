// Settings: the feature list, options and the editor for your own features.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Features

struct FeaturesPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var hub: FeatureHub
    @State private var editing: CustomItem?
    @State private var showingOptions: OptionsTarget?

    private struct OptionsTarget: Identifiable {
        var feature: Feature
        var id: String { feature.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Switch on what you want. Drag the ones in use to order the tabs, and choose where each one shows.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Menu("Add Your Own") {
                    ForEach(CustomItem.templates) { template in
                        Button(template.name) { editing = template }
                    }
                    Divider()
                    Button("Blank") { editing = CustomItem() }
                }
                .fixedSize()
            }
            List {
                Section("In use") {
                    ForEach(inUse, id: \.id) { feature in
                        row(feature)
                    }
                    .onMove(perform: move)
                }
                if !switchedOff.isEmpty {
                    Section("Switched off") {
                        ForEach(switchedOff, id: \.id) { feature in
                            row(feature)
                        }
                    }
                }
            }
            .animation(.default, value: store.data.disabled)
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(20)
        .sheet(item: $editing) { item in
            FeatureEditor(item: item,
                          isNew: !store.data.custom.contains(where: { $0.id == item.id }),
                          save: save,
                          delete: delete)
        }
        .sheet(item: $showingOptions) { target in
            OptionsSheet(feature: target.feature)
        }
    }

    private func row(_ feature: Feature) -> some View {
        let on = !store.data.disabled.contains(feature.id)
        return HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 16)
                .opacity(on ? 1 : 0)
                .help("Drag to change the order")
                .accessibilityHidden(true)
            IconTile(icon: feature.icon, tint: feature.tint)
                .opacity(on ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.name).fontWeight(.medium)
                Text(feature.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            if feature.hasPage || feature.usesNotch {
                placement(feature).disabled(!on)
            }
            if let custom = feature as? CustomFeature {
                Button("Edit…") { editing = custom.item }
            } else if feature.hasOptions {
                Button("Options…") { showingOptions = OptionsTarget(feature: feature) }
            }
            Toggle(feature.name, isOn: isOn(feature))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 6)
    }

    // MARK: Arranging

    // Where the feature shows: its tab, beside the notch, and who wins the notch.
    private func placement(_ feature: Feature) -> some View {
        let tab = feature.hasPage && hub.showsTab(feature)
        let notch = feature.usesNotch && hub.showsOnNotch(feature)
        let rank = hub.notchRank(feature)
        var summary = tab && notch ? "Tab and notch" : tab ? "Tab only" : notch ? "Notch only" : "Hidden"
        if notch && rank > 0 { summary += ", first" }
        if notch && rank < 0 { summary += ", last" }
        return Menu {
            if feature.hasPage {
                Toggle("Tab in the island", isOn: Binding(
                    get: { hub.showsTab(feature) },
                    set: { hub.setTab(feature, shown: $0) }))
            }
            if feature.usesNotch {
                Toggle("Beside the notch and drop-down messages", isOn: Binding(
                    get: { hub.showsOnNotch(feature) },
                    set: { hub.setOnNotch(feature, shown: $0) }))
                Picker("When two want the notch", selection: Binding(
                    get: { hub.notchRank(feature) },
                    set: { hub.setNotchRank(feature, $0) })) {
                    Text("Show this one first").tag(1)
                    Text("Normal").tag(0)
                    Text("Give way to others").tag(-1)
                }
                .pickerStyle(.inline)
                .disabled(!hub.showsOnNotch(feature))
            }
        } label: {
            Text(summary).monospacedDigit()
        }
        .fixedSize()
        .help("Where \(feature.name) shows")
        .accessibilityLabel("Where \(feature.name) shows: \(summary)")
    }

    private func isOn(_ feature: Feature) -> Binding<Bool> {
        let id = feature.id
        return Binding(
            get: { !store.data.disabled.contains(id) },
            set: { on in
                var list = store.data.disabled.filter { $0 != id }
                if !on { list.append(id) }
                store.data.disabled = list
            }
        )
    }

    private var inUse: [Feature] {
        hub.ordered.filter { !store.data.disabled.contains($0.id) }
    }

    private var switchedOff: [Feature] {
        hub.ordered.filter { store.data.disabled.contains($0.id) }
    }

    // The ones in use come first, in the order you drag them; the rest follow.
    private func move(from source: IndexSet, to destination: Int) {
        var ids = inUse.map { $0.id }
        ids.move(fromOffsets: source, toOffset: destination)
        store.data.order = ids + switchedOff.map { $0.id }
    }

    private func save(_ item: CustomItem) {
        var next = store.data
        if let index = next.custom.firstIndex(where: { $0.id == item.id }) {
            next.custom[index] = item
        } else {
            next.custom.append(item)
        }
        next.selectedPage = item.id
        store.data = next
    }

    private func delete(_ item: CustomItem) {
        var next = store.data
        next.custom.removeAll { $0.id == item.id }
        next.order.removeAll { $0 == item.id }
        next.disabled.removeAll { $0 == item.id }
        store.data = next
    }
}

struct OptionsSheet: View {
    var feature: Feature
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(feature.name) { feature.options() }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 420, height: 320)
    }
}

struct FeatureEditor: View {
    @State var item: CustomItem
    var isNew: Bool
    var save: (CustomItem) -> Void
    var delete: (CustomItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var testing = false
    @State private var testResult: String?

    private static let icons = [
        "star.fill", "heart.fill", "bolt.fill", "cloud.sun.fill", "globe", "link",
        "folder.fill", "terminal.fill", "cpu", "internaldrive", "wifi", "note.text",
        "book.fill", "graduationcap.fill", "calendar", "envelope.fill", "cart.fill", "gamecontroller.fill",
        "airplane", "house.fill", "lock.fill", "shield.fill", "camera.fill", "square.grid.2x2.fill"
    ]
    private let columns = Array(repeating: GridItem(.fixed(30), spacing: 4), count: 12)

    private var help: String {
        switch item.kind {
        case .command:
            return "Runs in Terminal’s shell with your permissions. Only use commands you understand."
        case .shortcuts:
            return "Each one becomes a button in the island."
        case .note:
            return "Shown in the island as written."
        }
    }

    private var isValid: Bool {
        !item.name.trimmingCharacters(in: .whitespaces).isEmpty
            && !item.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Name", text: $item.name)
                Picker("Type", selection: $item.kind) {
                    ForEach(CustomKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                iconGrid
                contentEditor
                if item.kind == .command {
                    Picker("Refresh every", selection: $item.seconds) {
                        Text("10 seconds").tag(10.0)
                        Text("1 minute").tag(60.0)
                        Text("5 minutes").tag(300.0)
                        Text("30 minutes").tag(1800.0)
                    }
                    Toggle("Show the first line when the island is closed", isOn: $item.showWhenClosed)
                }
            }
            .formStyle(.grouped)
            buttons
        }
        .frame(width: 540, height: 580)
    }

    private var iconGrid: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(FeatureEditor.icons, id: \.self) { name in
                Button {
                    item.icon = name
                } label: {
                    Image(systemName: name)
                        .frame(width: 30, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.accentColor.opacity(item.icon == name ? 0.3 : 0))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
            }
        }
    }

    private var contentEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.kind.title)
            if item.kind == .shortcuts {
                ButtonsEditor(content: $item.content)
            } else {
                TextEditor(text: $item.content)
                    .font(.system(size: 12, design: item.kind == .note ? .default : .monospaced))
                    .frame(height: 96)
            }
            Text(help)
                .font(.callout)
                .foregroundStyle(.secondary)
            if item.kind == .command { testRow }
        }
    }

    private var testRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Button("Test") { runTest() }
                .disabled(testing || !isValid)
            if let testResult {
                ScrollView {
                    Text(testResult)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 60)
            }
        }
    }

    private func runTest() {
        testing = true
        testResult = "Running…"
        let command = item.content
        Task {
            let result = await runShell(command)
            let text = result.output.isEmpty ? "No output" : String(result.output.prefix(1000))
            testResult = result.succeeded ? text : "Failed: " + text
            testing = false
        }
    }

    private var buttons: some View {
        HStack {
            if !isNew {
                Button("Delete…", role: .destructive) { confirmingDelete = true }
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(isNew ? "Add" : "Save") {
                save(item)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!isValid)
        }
        .padding(16)
        .confirmationDialog("Delete “\(item.name)”?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                delete(item)
                dismiss()
            }
        }
    }
}

// Edits the buttons as rows. They are stored as lines of "Name | target".
struct ButtonsEditor: View {
    @Binding var content: String
    @State private var rows: [Row] = []
    @State private var loaded = false

    struct Row: Identifiable, Equatable {
        var id = UUID()
        var name: String
        var target: String

        var isPath: Bool { target.hasPrefix("/") || target.hasPrefix("~") }

        var icon: String {
            if target.hasPrefix("shortcut:") { return "square.2.layers.3d.fill" }
            if target.contains("://") { return "globe" }
            return target.hasSuffix(".app") || !isPath ? "app.fill" : "folder.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach($rows) { $row in
                HStack(spacing: 8) {
                    Image(systemName: row.icon).frame(width: 20)
                    TextField("Name", text: $row.name)
                        .labelsHidden()
                        .frame(width: 130)
                    if row.isPath {
                        Text(row.target)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    } else {
                        TextField("Address", text: $row.target).labelsHidden()
                    }
                    Button {
                        rows.removeAll { $0.id == row.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(row.name)")
                }
                .textFieldStyle(.roundedBorder)
            }
            Menu("Add Button") {
                Button("Website") { rows.append(Row(name: "Website", target: "https://")) }
                Button("App…") { choose(apps: true) }
                Button("File or Folder…") { choose(apps: false) }
                Button("Apple Shortcut") { rows.append(Row(name: "Shortcut", target: "shortcut:Name")) }
            }
            .fixedSize()
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            rows = Shortcut.parse(content).map { Row(name: $0.name, target: $0.target) }
        }
        .onChange(of: rows) { _, new in
            content = new.map { row in
                let name = row.name.replacingOccurrences(of: "|", with: " ")
                return "\(name) | \(row.target)"
            }.joined(separator: "\n")
        }
    }

    private func choose(apps: Bool) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = !apps
        if apps {
            panel.allowedContentTypes = [UTType.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        rows.append(Row(name: url.deletingPathExtension().lastPathComponent, target: url.path))
    }
}
