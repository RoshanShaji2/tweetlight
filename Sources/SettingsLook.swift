// Settings: themes and appearance.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Themes

struct ThemesPane: View {
    @ObservedObject var store: SettingsStore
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
                Text("Change any theme in Appearance, then save it here.")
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
        let selected = store.data.look.matches(theme.look)
        return VStack(spacing: 6) {
            Button {
                store.apply(theme)
            } label: {
                ThemeSample(look: theme.look, photo: store.photo(for: theme.look))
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

struct ThemeSample: View {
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
            .background(IslandBackground(look: look, photo: photo))
            .clipShape(shape)
            .overlay(shape.stroke(look.accent.color.opacity(look.outline), lineWidth: 1.5))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }
}

// MARK: - Look

// A small copy of the open island, so changes show up here straight away.
struct LookPreview: View {
    var look: Look
    var photo: NSImage?

    private var shape: IslandShape {
        IslandShape(flare: 12, corner: CGFloat(look.corner))
    }

    var body: some View {
        ZStack(alignment: .top) {
            SampleDesktop()
            island
                .shadow(color: .black.opacity(look.background == .glass ? 0 : 0.4), radius: 14, y: 6)
        }
        .frame(width: 520, height: 168)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityHidden(true)
    }

    private var island: some View {
        VStack(spacing: 14) {
            HStack(spacing: 13) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(look.ink.opacity(0.16))
                    .frame(width: 52, height: 52)
                    .overlay(Image(systemName: "music.note").font(.system(size: 21)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Song title").font(.system(size: 15, weight: .semibold))
                    Text("Artist").font(.system(size: 13)).opacity(0.65)
                }
                Spacer()
                Text("24:59")
                    .font(.system(size: 34, weight: .light).monospacedDigit())
                    .foregroundStyle(look.accent.color)
            }
            ZStack(alignment: .leading) {
                Capsule().fill(look.ink.opacity(0.25))
                Capsule().fill(look.ink).frame(width: 140)
            }
            .frame(height: 6)
        }
        .fontDesign(look.font.design)
        .foregroundStyle(look.ink)
        .padding(.horizontal, 32)
        .frame(width: 440, height: 134)
        .background(IslandBackground(look: look, photo: photo))
        .clipShape(shape)
        .overlay(shape.stroke(look.accent.color.opacity(look.outline), lineWidth: 1.5))
    }
}

struct LookPane: View {
    @ObservedObject var store: SettingsStore
    @State private var photoFailed = false

    var body: some View {
        VStack(spacing: 8) {
            LookPreview(look: store.data.look, photo: store.photo(for: store.data.look))
                .padding(.top, 20)
            form
        }
        .alert("That photo couldn’t be opened", isPresented: $photoFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try a JPEG, PNG or HEIC file.")
        }
    }

    private var form: some View {
        Form {
            Section("Background") {
                Picker("Style", selection: $store.data.look.background) {
                    ForEach(BackgroundKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                backgroundOptions
                Picker("Detail", selection: $store.data.look.trim) {
                    ForEach(Trim.allCases, id: \.self) { trim in
                        Text(trim.title).tag(trim)
                    }
                }
                Toggle("Also use it when the island is closed", isOn: $store.data.useWhenClosed)
            }
            Section("Text and accent") {
                Picker("Font", selection: $store.data.look.font) {
                    ForEach(FontChoice.allCases, id: \.self) { font in
                        Text(font.title).tag(font)
                    }
                }
                Picker("Text colour", selection: $store.data.look.textTone) {
                    Text("Automatic").tag(TextTone.auto)
                    Text("White").tag(TextTone.white)
                    Text("Black").tag(TextTone.black)
                }
                Toggle("Glow in the album’s colour while music plays", isOn: $store.data.look.glow)
                ColorPicker("Accent colour", selection: color(\.accent), supportsOpacity: false)
            }
            Section("Music") {
                Picker("Player", selection: $store.data.look.player) {
                    ForEach(PlayerStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
            }
            Section("Shape") {
                Slider(value: $store.data.openWidth, in: 480...Double(IslandLayout.maxOpenWidth)) {
                    Text("Width")
                }
                Slider(value: $store.data.look.corner, in: 8...48) { Text("Corners") }
                Slider(value: $store.data.look.outline, in: 0...1) { Text("Outline") }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var backgroundOptions: some View {
        switch store.data.look.background {
        case .black:
            EmptyView()
        case .color:
            ColorPicker("Colour", selection: color(\.color1), supportsOpacity: false)
        case .gradient:
            ColorPicker("First colour", selection: color(\.color1), supportsOpacity: false)
            ColorPicker("Second colour", selection: color(\.color2), supportsOpacity: false)
            Toggle("Moving colours", isOn: $store.data.look.animated)
            if !store.data.look.animated {
                Slider(value: $store.data.look.angle, in: 0...360) { Text("Angle") }
            }
        case .photo:
            LabeledContent("Photo") {
                Button(store.data.look.photoFile.isEmpty ? "Choose Photo…" : "Change Photo…") { choosePhoto() }
            }
            Picker("Show the", selection: $store.data.look.photoSpot) {
                Text("Top").tag(PhotoSpot.top)
                Text("Middle").tag(PhotoSpot.middle)
                Text("Bottom").tag(PhotoSpot.bottom)
            }
            Slider(value: $store.data.look.photoDarken, in: 0...0.85) { Text("Darken") }
            Slider(value: $store.data.look.photoBlur, in: 0...20) { Text("Blur") }
        case .glass:
            Slider(value: $store.data.look.photoDarken, in: 0...0.85) { Text("Darken") }
        }
    }

    private func color(_ path: WritableKeyPath<Look, RGB>) -> Binding<Color> {
        Binding(
            get: { store.data.look[keyPath: path].color },
            set: { store.data.look[keyPath: path] = RGB($0) }
        )
    }

    private func choosePhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            photoFailed = !store.setPhoto(from: url)
        }
    }
}
