// The Settings window: the sidebar and the General page.

import AppKit
import AVFoundation
import EventKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, themes, appearance, features

    var id: SettingsPage { self }

    var title: String {
        switch self {
        case .general: return "General"
        case .themes: return "Themes"
        case .appearance: return "Appearance"
        case .features: return "Features"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .themes: return "swatchpalette.fill"
        case .appearance: return "paintbrush.fill"
        case .features: return "square.grid.2x2.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: return .gray
        case .themes: return .purple
        case .appearance: return .blue
        case .features: return .orange
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var hub: FeatureHub
    @StateObject private var preview: PreviewModel
    @State private var page: SettingsPage? = .general

    init(store: SettingsStore, hub: FeatureHub, island: IslandState) {
        self.store = store
        self.hub = hub
        _preview = StateObject(wrappedValue: PreviewModel(store: store, hub: hub, island: island))
    }

    var body: some View {
        GeometryReader { proxy in
            // A narrow window keeps only the icons in the sidebar; a short one gets a smaller preview.
            let compact = proxy.size.width < 720
            HStack(spacing: 0) {
                sidebar(compact: compact)
                Divider()
                VStack(spacing: 0) {
                    LivePreview(model: preview, state: preview.state, store: store, hub: hub,
                                height: proxy.size.height < 700 ? 140 : 200)
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .frame(minWidth: 560, minHeight: 540)
    }

    private func sidebar(compact: Bool) -> some View {
        List(SettingsPage.allCases, selection: $page) { item in
            HStack(spacing: 10) {
                IconTile(icon: item.icon, tint: item.tint, size: 24)
                if !compact { Text(item.title) }
            }
            .padding(.vertical, 4)
            .help(item.title)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .tag(item)
        }
        .listStyle(.sidebar)
        .frame(width: compact ? 64 : 188)
    }

    @ViewBuilder
    private var detail: some View {
        switch page ?? .general {
        case .general: GeneralPane(store: store)
        case .themes: ThemesPane(store: store, page: $page)
        case .appearance: LookPane(store: store, preview: preview)
        case .features: FeaturesPane(store: store, hub: hub)
        }
    }
}

struct IconTile: View {
    var icon: String
    var tint: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(tint)
                    .brightness(-0.12)
            )
            .accessibilityHidden(true)
    }
}

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var store: SettingsStore
    @State private var opensAtLogin = false
    @State private var calendarStatus = ""
    @State private var cameraStatus = ""
    @State private var confirmingReset = false
    @State private var problem: String?

    private var showingProblem: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    }

    var body: some View {
        Form {
            opening
            closed
            Section("Where it shows") {
                Picker("Display", selection: $store.data.display) {
                    Text("The one with the notch").tag(DisplayChoice.notch)
                    Text("The one with the menu bar").tag(DisplayChoice.main)
                }
                Toggle("Show over full-screen apps", isOn: $store.data.overFullScreen)
                Toggle("Open Tweetlight at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        guard on != LoginItem.isOn else { return }
                        LoginItem.set(on)
                        opensAtLogin = LoginItem.isOn
                    }
            }
            permissions
            backup
        }
        .formStyle(.grouped)
        .onAppear { readStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            readStatus()
        }
        .alert(problem ?? "", isPresented: showingProblem) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog("Reset all settings?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) { store.resetEverything() }
        } message: {
            Text("This removes your own themes and features. Tasks, notes and shelf files stay.")
        }
    }

    private var opening: some View {
        Section("Opening") {
            FitPicker(title: "Open the island when I", selection: $store.data.openMode) {
                Text("Point at it").tag(OpenMode.hover)
                Text("Click it").tag(OpenMode.click)
            }
            if store.data.openMode == .hover {
                Picker("Open", selection: $store.data.openDelay) {
                    Text("Straight away").tag(0.0)
                    Text("After a short pause").tag(0.06)
                    Text("After a longer pause").tag(0.3)
                }
            }
            Toggle("Start on what’s active, like a running timer", isOn: $store.data.openOnActive)
            Toggle("Swipe with two fingers to change tabs", isOn: $store.data.swipeTabs)
        }
    }

    private var closed: some View {
        Section("While closed") {
            Toggle("Show messages, like a new song or headphones", isOn: $store.data.songPeek)
            Toggle("Show a second activity in its own bubble", isOn: $store.data.secondBubble)
        }
    }

    private var permissions: some View {
        Section("Permissions") {
            permission("Calendar", status: calendarStatus, page: "Privacy_Calendars")
            permission("Camera, for Mirror", status: cameraStatus, page: "Privacy_Camera")
            permission("Spotify and Music", status: "macOS asks the first time", page: "Privacy_Automation")
        }
    }

    private func permission(_ name: String, status: String, page: String) -> some View {
        LabeledContent(name) {
            HStack(spacing: 10) {
                Text(status).foregroundStyle(.secondary)
                Button("Open") {
                    let address = "x-apple.systempreferences:com.apple.preference.security?" + page
                    if let url = URL(string: address) { NSWorkspace.shared.open(url) }
                }
                .accessibilityLabel("Open \(name) permission")
            }
        }
    }

    private var backup: some View {
        Section("Your settings") {
            HStack {
                Button("Export…") { exportSettings() }
                Button("Import…") { importSettings() }
                Spacer()
                Button("Reset…", role: .destructive) { confirmingReset = true }
            }
        }
    }

    private func readStatus() {
        opensAtLogin = LoginItem.isOn
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: calendarStatus = "Allowed"
        case .notDetermined: calendarStatus = "Not asked yet"
        default: calendarStatus = "Off"
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: cameraStatus = "Allowed"
        case .notDetermined: cameraStatus = "Not asked yet"
        default: cameraStatus = "Off"
        }
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Tweetlight settings.json"
        panel.allowedContentTypes = [UTType.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !store.exportSettings(to: url) { problem = "The settings couldn’t be saved there." }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.message = "This replaces your current settings. Commands in the file start switched off."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !store.importSettings(from: url) { problem = "That isn’t a Tweetlight settings file." }
    }
}
