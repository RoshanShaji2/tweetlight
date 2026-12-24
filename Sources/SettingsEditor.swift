// Settings: the theme editor. Every value of a Look has a control here.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum LookPart: String, CaseIterable {
    case background, detail, text, shape, music, volume, lights, gauges, motion

    var title: String {
        switch self {
        case .background: return "Background"
        case .detail: return "Detail"
        case .text: return "Text"
        case .shape: return "Shape"
        case .music: return "Music"
        case .volume: return "Volume"
        case .lights: return "Lights"
        case .gauges: return "Gauges"
        case .motion: return "Motion"
        }
    }
}

struct LookPane: View {
    @ObservedObject var store: SettingsStore
    var preview: PreviewModel
    @State private var part = LookPart.background
    @State private var photoFailed = false
    @State private var naming = false
    @State private var newName = ""

    private var look: Look { store.data.look }

    var body: some View {
        VStack(spacing: 12) {
            header
            ChipPicker(options: LookPart.allCases, selection: $part) { $0.title }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
            Form { controls }
                .formStyle(.grouped)
        }
        .padding(.top, 16)
        .onChange(of: part) { _, part in
            // Turn to a tab where this part is easy to see.
            switch part {
            case .music: preview.show(page: "music")
            case .volume: preview.show(page: "sound")
            case .lights: preview.show(page: "lights")
            case .gauges: preview.show(page: "dashboard")
            case .text: preview.show(page: "timer")
            default: preview.mode = .open
            }
        }
        .alert("That photo couldn’t be opened", isPresented: $photoFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try a JPEG, PNG or HEIC file.")
        }
        .alert("Name this theme", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                store.saveTheme(named: name.isEmpty ? "My theme" : name)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // The buttons move under the name when the window is too narrow for one row.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                themeName
                Spacer(minLength: 12)
                themeButtons
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) { themeName }
                HStack(spacing: 10) { themeButtons }
            }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var themeName: some View {
        if let base = store.baseTheme {
            Text(store.isChanged ? "\(base.name), changed" : base.name)
                .fontWeight(.medium)
                .lineLimit(1)
            if store.isChanged {
                Button("Undo Changes") { store.apply(base) }
            }
        }
    }

    @ViewBuilder
    private var themeButtons: some View {
        if let own = store.ownBaseTheme, store.isChanged {
            Button("Update “\(own.name)”") { store.updateOwnTheme() }
        }
        Button("Save as Theme…") {
            newName = ""
            naming = true
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch part {
        case .background: backgroundControls
        case .detail: detailControls
        case .text: textControls
        case .shape: shapeControls
        case .music: musicControls
        case .volume: volumeControls
        case .lights: lightControls
        case .gauges: gaugeControls
        case .motion: motionControls
        }
    }

    // MARK: Background

    @ViewBuilder
    private var backgroundControls: some View {
        Section {
            FitPicker(title: "Style", selection: $store.data.look.background) {
                ForEach(BackgroundKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            switch look.background {
            case .black:
                EmptyView()
            case .color:
                color("Colour", \.color1)
            case .gradient:
                color("First colour", \.color1)
                color("Second colour", \.color2)
                Toggle("Moving colours", isOn: $store.data.look.animated)
                if look.animated {
                    slider("Speed", \.motionSpeed, 0.2...3, percent)
                } else {
                    Picker("Direction", selection: $store.data.look.gradientKind) {
                        ForEach(GradientKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    if look.gradientKind == .linear { slider("Angle", \.angle, 0...360, degrees) }
                }
            case .photo:
                LabeledContent("Photo") {
                    Button(look.photoFile.isEmpty ? "Choose Photo…" : "Change Photo…") { choosePhoto() }
                }
                Picker("Show the", selection: $store.data.look.photoSpot) {
                    Text("Top").tag(PhotoSpot.top)
                    Text("Middle").tag(PhotoSpot.middle)
                    Text("Bottom").tag(PhotoSpot.bottom)
                }
                slider("Darken", \.photoDarken, 0...0.85, percent)
                slider("Blur", \.photoBlur, 0...20, points)
            case .glass:
                slider("Darken", \.photoDarken, 0...0.85, percent)
            }
        }
        Section {
            Toggle("Also use it when the island is closed", isOn: $store.data.useWhenClosed)
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detailControls: some View {
        Section {
            Picker("Detail", selection: $store.data.look.trim) {
                ForEach(Trim.allCases, id: \.self) { trim in
                    Text(trim.title).tag(trim)
                }
            }
            if look.trim != .none {
                if look.trim != .wood {
                    Toggle("Use the theme’s own colour", isOn: $store.data.look.trimUsesAccent)
                    if !look.trimUsesAccent { color("Colour", \.trimColor) }
                }
                slider("Strength", \.trimStrength, 0.2...3, percent)
                slider("Size", \.trimSize, 0.5...2, percent)
                if look.trim == .stars { slider("Twinkle speed", \.motionSpeed, 0.2...3, percent) }
            }
        }
    }

    // MARK: Text

    @ViewBuilder
    private var textControls: some View {
        Section("Text") {
            Picker("Font", selection: $store.data.look.font) {
                ForEach(FontChoice.allCases, id: \.self) { font in
                    Text(font.title).tag(font)
                }
            }
            Picker("Text colour", selection: $store.data.look.textTone) {
                Text("Automatic").tag(TextTone.auto)
                Text("White").tag(TextTone.white)
                Text("Black").tag(TextTone.black)
                Text("My colour").tag(TextTone.custom)
            }
            if look.textTone == .custom { color("My colour", \.inkColor) }
            color("Accent colour", \.accent)
        }
        Section("Buttons") {
            Picker("Shape", selection: $store.data.look.buttonShape) {
                ForEach(ButtonShape.allCases, id: \.self) { shape in
                    Text(shape.title).tag(shape)
                }
            }
            slider("Fill", \.buttonFill, 0.05...0.45, percent)
            Picker("Selected tab", selection: $store.data.look.tabMark) {
                ForEach(TabMark.allCases, id: \.self) { mark in
                    Text(mark.title).tag(mark)
                }
            }
        }
    }

    // MARK: Shape

    @ViewBuilder
    private var shapeControls: some View {
        Section("Shape") {
            LabeledContent("Width") {
                HStack {
                    Slider(value: $store.data.openWidth, in: 480...Double(IslandLayout.maxOpenWidth))
                    Text(points(store.data.openWidth)).monospacedDigit().frame(width: 52, alignment: .trailing)
                }
            }
            slider("Corners", \.corner, 8...48, points)
            slider("Corners when closed", \.closedCorner, 4...18, points)
            slider("Top curve", \.flare, 0...20, points)
        }
        Section("Edge") {
            slider("Outline", \.outline, 0...1, percent)
            if look.outline > 0 {
                slider("Outline width", \.outlineWidth, 0.5...5, points)
                Toggle("Outline in the accent colour", isOn: $store.data.look.outlineUsesAccent)
                if !look.outlineUsesAccent { color("Outline colour", \.outlineColor) }
            }
            if look.background != .glass { slider("Shadow", \.shadow, 0...0.9, percent) }
        }
    }

    // MARK: Music

    @ViewBuilder
    private var musicControls: some View {
        Section("Player") {
            Picker("Player", selection: $store.data.look.player) {
                ForEach(PlayerStyle.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            if look.player == .cassette { color("Cassette colour", \.cassetteColor) }
            if look.player == .vinyl { color("Record colour", \.recordColor) }
            Toggle("Song bar in the accent colour", isOn: $store.data.look.tintProgress)
        }
        Section("Sound bars") {
            Picker("Style", selection: $store.data.look.wave) {
                ForEach(WaveStyle.allCases, id: \.self) { wave in
                    Text(wave.title).tag(wave)
                }
            }
            if look.wave != .none {
                Picker("Colour", selection: $store.data.look.waveTint) {
                    ForEach(WaveTint.allCases, id: \.self) { tint in
                        Text(tint.title).tag(tint)
                    }
                }
            }
        }
        Section("Glow") {
            Toggle("Glow in the album’s colour", isOn: $store.data.look.glow)
            if look.glow { slider("Strength", \.glowStrength, 0.05...0.8, percent) }
        }
    }

    // MARK: Lights

    @ViewBuilder
    private var lightControls: some View {
        Section("Brightness and keyboard light style") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(LightStyle.allCases, id: \.self) { style in
                    lightCard(style)
                }
            }
            Text(look.lightStyle.summary).foregroundStyle(.secondary)
        }
    }

    // A small, still sample of each style.
    private func lightCard(_ style: LightStyle) -> some View {
        let isSelected = look.lightStyle == style
        return Button {
            store.data.look.lightStyle = style
        } label: {
            VStack(spacing: 6) {
                LightsBody(style: style, screen: 0.72, keys: 0.4, automatic: true, actions: LightActions())
                    .environment(\.look, look)
                    .environment(\.ink, .white)
                    .environment(\.accent, look.accentOnBlack)
                    .environment(\.onAccent, look.accent.luminance > 0.18 ? .black : .white)
                    .foregroundStyle(.white)
                    .frame(width: 456, height: 118)
                    .scaleEffect(0.32)
                    .frame(width: 146, height: 46)
                    .allowsHitTesting(false)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: isSelected ? 3 : 0))
                Text(style.title)
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.title): \(style.summary)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Volume

    @ViewBuilder
    private var volumeControls: some View {
        Section("Style") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10)], spacing: 10) {
                ForEach(VolumeStyle.allCases, id: \.self) { style in
                    volumeCard(style)
                }
            }
        }
        Section("Colours") {
            Toggle("Show the number", isOn: $store.data.look.volumeNumber)
            Toggle("Lights in the accent colour", isOn: $store.data.look.volumeUsesAccent)
            if !look.volumeUsesAccent { color("Light colour", \.volumeColor) }
            Toggle("Original knob colour", isOn: $store.data.look.knobUsesOwnColor)
            if !look.knobUsesOwnColor { color("Knob colour", \.knobColor) }
        }
        Section("Beside the notch") {
            Picker("When the volume changes", selection: $store.data.look.volumeHint) {
                ForEach(VolumeHint.allCases, id: \.self) { hint in
                    Text(hint.title).tag(hint)
                }
            }
        }
    }

    private func volumeCard(_ style: VolumeStyle) -> some View {
        let isSelected = look.volumeStyle == style
        return Button {
            store.data.look.volumeStyle = style
        } label: {
            VStack(spacing: 6) {
                VolumeFace(style: style, level: 0.65)
                    .environment(\.look, look)
                    .environment(\.ink, .white)
                    .environment(\.accent, look.accentOnBlack)
                    .foregroundStyle(.white)
                    .scaleEffect(0.6)
                    .frame(width: 96, height: 74)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: isSelected ? 3 : 0))
                Text(style.title)
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Gauges

    @ViewBuilder
    private var gaugeControls: some View {
        Section {
            color("Needles and red zone", \.needleColor)
            Toggle("Radio and stereo screens in the accent colour", isOn: $store.data.look.displayUsesAccent)
            if !look.displayUsesAccent { color("Screen colour", \.displayColor) }
        }
    }

    // MARK: Motion

    @ViewBuilder
    private var motionControls: some View {
        Section {
            slider("Opening speed", \.speed, 0.5...2.5, percent)
            slider("Bounce", \.bounce, 0...0.5, percent)
            Toggle("Blur content in and out", isOn: $store.data.look.softFocus)
        }
    }

    // MARK: Rows

    private func slider(_ title: String, _ path: WritableKeyPath<Look, Double>, _ range: ClosedRange<Double>,
                        _ show: (Double) -> String) -> some View {
        let value = Binding(
            get: { store.data.look[keyPath: path] },
            set: { store.data.look[keyPath: path] = $0 }
        )
        return LabeledContent(title) {
            HStack {
                Slider(value: value, in: range).accessibilityLabel(title)
                Text(show(value.wrappedValue)).monospacedDigit().frame(width: 52, alignment: .trailing)
            }
        }
    }

    private func color(_ title: String, _ path: WritableKeyPath<Look, RGB>) -> some View {
        let value = Binding(
            get: { store.data.look[keyPath: path].color },
            set: { store.data.look[keyPath: path] = RGB($0) }
        )
        return ColorPicker(title, selection: value, supportsOpacity: false)
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
    private func points(_ value: Double) -> String { "\(Int(value.rounded())) pt" }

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
