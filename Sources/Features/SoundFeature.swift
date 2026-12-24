// A car sound system for the Mac: a volume knob, mute and where the sound goes.

import CoreAudio
import SwiftUI

final class SoundFeature: Feature {
    @Published private(set) var level: Double?
    @Published private(set) var muted = false
    @Published private(set) var outputs: [AudioOutput] = []
    @Published private(set) var selected: AudioObjectID?

    private var ticker: Timer?

    // Changes the style from the island itself. Filled in by AppDelegate.
    static var chooseStyle: (VolumeStyle) -> Void = { _ in }

    init() {
        super.init(id: "sound", name: "Sound System", icon: "hifispeaker.2.fill",
                   summary: "A volume knob, mute, and a switch between speakers and headphones", tint: .indigo)
    }

    override func stop() { islandClosed() }

    override func islandOpened() {
        update()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    override func islandClosed() {
        ticker?.invalidate()
        ticker = nil
    }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(SoundPage(feature: self))
    }

    func setLevel(_ value: Double) {
        guard let selected, level != nil else { return }
        let next = min(max(value, 0), 1)
        level = next
        if muted && next > 0 { setMuted(false) }
        AudioOutput.setVolume(next, of: selected)
    }

    // Two fingers or a scroll wheel over the control.
    override func scrolled(up amount: Double, onLeft: Bool) {
        guard onLeft, let level else { return }
        setLevel(level + amount / 450)
    }

    func setMuted(_ on: Bool) {
        guard let selected else { return }
        AudioOutput.setMuted(on, of: selected)
        muted = on
    }

    func choose(_ output: AudioOutput) {
        AudioOutput.use(output.id)
        update()
    }

    private func update() {
        let found = AudioOutput.all()
        if found != outputs { outputs = found }
        let now = AudioOutput.current()
        if now != selected { selected = now }
        guard let now else {
            level = nil
            return
        }
        let volume = AudioOutput.volume(of: now)
        if volume != level { level = volume }
        let silent = AudioOutput.isMuted(now)
        if silent != muted { muted = silent }
    }
}

struct SoundPage: View {
    @ObservedObject var feature: SoundFeature
    @Environment(\.ink) private var ink

    var body: some View {
        HStack(spacing: 22) {
            VolumeControl(level: feature.level ?? 0, isOff: feature.muted || feature.level == nil,
                          change: { feature.setLevel($0) },
                          toggleMute: { feature.setMuted(!feature.muted) })
                .disabled(feature.level == nil)
                .contextMenu {
                    ForEach(VolumeStyle.allCases, id: \.self) { style in
                        Button(style.title) { SoundFeature.chooseStyle(style) }
                    }
                }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(feature.level == nil ? "Volume is set on the device" : "Sound goes to")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Button {
                        feature.setMuted(!feature.muted)
                    } label: {
                        Image(systemName: feature.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 26)
                            .background(Capsule().fill(ink.opacity(feature.muted ? 0.3 : 0.15)))
                    }
                    .buttonStyle(IslandButtonStyle(lifts: true))
                    .accessibilityLabel(feature.muted ? "Unmute" : "Mute")
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(feature.outputs) { output in
                            row(output)
                        }
                    }
                }
            }
            .frame(height: 114)
        }
    }

    private func row(_ output: AudioOutput) -> some View {
        let isSelected = output.id == feature.selected
        return Button {
            feature.choose(output)
        } label: {
            HStack(spacing: 8) {
                Text(output.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if isSelected { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ink.opacity(isSelected ? 0.22 : 0.1)))
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
