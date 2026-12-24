// The live preview at the top of Settings. It is the real island view with the
// real settings, so every change shows up here as it happens.

import SwiftUI

enum PreviewMode: String, CaseIterable {
    case open, closed, message

    var title: String {
        switch self {
        case .open: return "Open"
        case .closed: return "Closed"
        case .message: return "New song"
        }
    }
}

@MainActor
final class PreviewModel: ObservableObject {
    let state: IslandState
    @Published var mode = PreviewMode.open {
        didSet { update() }
    }

    private let store: SettingsStore
    private let hub: FeatureHub
    private var replayTask: Task<Void, Never>?

    init(store: SettingsStore, hub: FeatureHub, island: IslandState) {
        self.store = store
        self.hub = hub
        state = IslandState(store: store, hub: hub)
        state.isPreview = true
        state.notch = island.notch
        state.hasNotch = island.hasNotch
        state.isOpen = true
        hub.previewFeature = state.page
    }

    func show(page: String) {
        state.previewPage = page
        if mode == .open { update() } else { mode = .open }
    }

    // Closes and opens again, to show a change in speed or bounce.
    func replay(after delay: Double = 0) {
        replayTask?.cancel()
        replayTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            mode = .closed
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            mode = .open
        }
    }

    // Turns the preview to whatever was just changed.
    func react(from old: SettingsData, to new: SettingsData) {
        let before = old.look
        let after = new.look
        if new.selectedPage != old.selectedPage { state.previewPage = new.selectedPage }

        if before.matches(after) {
            reactToOptions(from: old, to: new)
        } else if before.volumeHint != after.volumeHint {
            mode = .closed
            state.previewVolume = true
        } else if before.closedCorner != after.closedCorner && old.baseTheme == new.baseTheme {
            mode = .closed
        } else if before.speed != after.speed || before.bounce != after.bounce
                    || before.softFocus != after.softFocus {
            replay(after: 0.3)
        } else if old.baseTheme == new.baseTheme, let page = pageShowing(before, after) {
            show(page: page)
        } else {
            mode = .open
        }
    }

    private func reactToOptions(from old: SettingsData, to new: SettingsData) {
        if new.songPeek != old.songPeek {
            mode = .message
        } else if new.secondBubble != old.secondBubble || new.useWhenClosed != old.useWhenClosed {
            mode = .closed
        } else if let added = old.disabled.first(where: { !new.disabled.contains($0) }) {
            show(page: added)
        } else if new.disabled != old.disabled || new.order != old.order
                    || new.custom != old.custom || new.openWidth != old.openWidth {
            if let page = state.previewPage, new.disabled.contains(page) { state.previewPage = nil }
            if mode == .open { update() } else { mode = .open }
        }
    }

    // The tab where a changed value can be seen best.
    private func pageShowing(_ a: Look, _ b: Look) -> String? {
        if a.player != b.player || a.cassetteColor != b.cassetteColor || a.recordColor != b.recordColor
            || a.tintProgress != b.tintProgress { return "music" }
        if a.wave != b.wave || a.waveTint != b.waveTint || a.glow != b.glow
            || a.glowStrength != b.glowStrength { return "music" }
        if a.volumeStyle != b.volumeStyle || a.volumeNumber != b.volumeNumber
            || a.volumeUsesAccent != b.volumeUsesAccent || a.volumeColor != b.volumeColor { return "sound" }
        if a.knobUsesOwnColor != b.knobUsesOwnColor || a.knobColor != b.knobColor { return "sound" }
        if a.needleColor != b.needleColor { return "dashboard" }
        if a.lightStyle != b.lightStyle { return "lights" }
        if a.displayUsesAccent != b.displayUsesAccent || a.displayColor != b.displayColor { return "radio" }
        if a.buttonShape != b.buttonShape || a.buttonFill != b.buttonFill { return "timer" }
        return nil
    }

    private func update() {
        state.isOpen = mode == .open
        state.previewPeek = mode == .message
        state.previewVolume = false
        hub.previewFeature = mode == .open ? state.page : nil
    }
}

struct LivePreview: View {
    @ObservedObject var model: PreviewModel
    @ObservedObject var state: IslandState
    @ObservedObject var store: SettingsStore
    @ObservedObject var hub: FeatureHub

    var height: CGFloat = 200

    private var stage: CGSize {
        CGSize(width: CGFloat(store.data.openWidth) + 56,
               height: state.notch.height + state.topGap + IslandLayout.pageHeight + 22)
    }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                let scale = min(proxy.size.width / stage.width, height / stage.height, 1)
                ZStack(alignment: .top) {
                    SampleDesktop()
                    island
                        .frame(width: stage.width, height: stage.height)
                        .scaleEffect(scale, anchor: .top)
                        .frame(width: proxy.size.width, height: height, alignment: .top)
                }
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            // The buttons move under the picker when the window is narrow.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    modePicker
                    Spacer(minLength: 12)
                    actions
                }
                VStack(alignment: .leading, spacing: 8) {
                    modePicker
                    HStack(spacing: 10) { actions }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .onChange(of: store.data) { old, new in
            model.react(from: old, to: new)
        }
    }

    private var modePicker: some View {
        Picker("Preview", selection: $model.mode) {
            ForEach(PreviewMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private var actions: some View {
        Button("Play Opening") { model.replay() }
        // With Closed picked, this shows a sample activity beside the real notch.
        Button("Show on Notch") {
            if model.mode == .closed { store.testClosed() } else { store.showIsland() }
        }
        .help("With Closed picked, shows a sample timer beside the notch for 8 seconds")
    }

    private var island: some View {
        IslandView(state: state, store: store, hub: hub)
            .overlay(alignment: .top) {
                // Stands in for the camera, which covers this part on the real screen.
                if state.hasNotch {
                    IslandShape(flare: 4, corner: 10)
                        .fill(Color.black)
                        .frame(width: state.notch.width, height: state.notch.height)
                        .allowsHitTesting(false)
                }
            }
    }
}
