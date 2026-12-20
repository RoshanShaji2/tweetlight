// Settings: the theme gallery.

import AppKit
import SwiftUI

// MARK: - Themes

struct ThemesPane: View {
    @ObservedObject var store: SettingsStore
    @Binding var page: SettingsPage?
    @State private var naming = false
    @State private var newName = ""
    @State private var deleting: Theme?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    private var confirmingDelete: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Essentials").font(.headline)
                    grid(Theme.builtIn, canDelete: false)
                    Text("Cars").font(.headline)
                    grid(Theme.cars, canDelete: false)
                    Text("Old music players").font(.headline)
                    grid(Theme.music, canDelete: false)
                    if !store.data.themes.isEmpty {
                        Text("Your themes").font(.headline)
                        grid(store.data.themes, canDelete: true)
                    }
                }
                .padding(4)
            }
            HStack {
                Button("Save Current Look as Theme…") {
                    newName = ""
                    naming = true
                }
                Spacer()
                Text("Every part of a theme can be changed in Appearance.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .alert("Name this theme", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                store.saveTheme(named: name.isEmpty ? "My theme" : name)
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: confirmingDelete) {
            Button("Delete", role: .destructive) {
                if let theme = deleting { store.deleteTheme(theme) }
                deleting = nil
            }
        }
    }

    private func grid(_ themes: [Theme], canDelete: Bool) -> some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(themes) { theme in
                card(theme, canDelete: canDelete)
            }
        }
    }

    private func card(_ theme: Theme, canDelete: Bool) -> some View {
        let selected = store.data.baseTheme == theme.id
        return VStack(spacing: 6) {
            Button {
                store.apply(theme)
            } label: {
                ThemeSample(look: theme.look, photo: store.photo(for: theme.look))
                    .equatable()
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: selected ? 3 : 0)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.name)
            .accessibilityAddTraits(selected ? .isSelected : [])
            HStack(spacing: 6) {
                Text(theme.name).fontWeight(selected ? .semibold : .regular).lineLimit(1)
                if selected {
                    Button("Customise") { page = .appearance }
                        .controlSize(.small)
                }
                if canDelete {
                    Button {
                        deleting = theme
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Delete \(theme.name)")
                }
            }
        }
    }
}

// A neutral desktop to show the island on.
struct SampleDesktop: View {
    var body: some View {
        LinearGradient(colors: [Color(.sRGB, red: 0.50, green: 0.64, blue: 0.82, opacity: 1),
                                Color(.sRGB, red: 0.68, green: 0.62, blue: 0.80, opacity: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// Drawn once and left alone until the theme changes, so the gallery stays fast.
struct ThemeSample: View, Equatable {
    var look: Look
    var photo: NSImage?

    private var shape: IslandShape {
        IslandShape(flare: 6, corner: CGFloat(look.corner) * 0.5)
    }

    var body: some View {
        ZStack(alignment: .top) {
            SampleDesktop()
            HStack(spacing: 10) {
                Text("12:45")
                    .font(.system(size: 19, weight: .semibold, design: look.font.design))
                    .foregroundStyle(look.ink)
                Circle().fill(look.accent.color).frame(width: 14, height: 14)
            }
            .frame(width: 128, height: 58)
            .background(IslandBackground(look: look, photo: photo, moves: false))
            .clipShape(shape)
            .overlay(shape.stroke(look.outlineTint.opacity(look.outline), lineWidth: CGFloat(look.outlineWidth)))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }
}

