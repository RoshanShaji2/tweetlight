// A car sound system for the Mac: a volume knob, mute and where the sound goes.

import CoreAudio
import SwiftUI

final class SoundFeature: Feature {
    @Published private(set) var level: Double?
    @Published private(set) var muted = false
    @Published private(set) var outputs: [AudioOutput] = []
    @Published private(set) var selected: AudioObjectID?

    private var ticker: Timer?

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
        HStack(spacing: 24) {
            VolumeKnob(level: feature.level ?? 0, dimmed: feature.muted || feature.level == nil) {
                feature.setLevel($0)
            }
            .disabled(feature.level == nil)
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

// Drag up or right to turn it up, down or left to turn it down.
struct VolumeKnob: View {
    var level: Double           // 0 to 1
    var dimmed: Bool
    var change: (Double) -> Void

    @State private var start: Double?
    @Environment(\.look) private var look
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent

    private let size: CGFloat = 114
    private let sweep = 270.0

    var body: some View {
        ZStack {
            dots
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.38), Color(white: 0.13)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 80, height: 80)
                .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.28)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 68, height: 68)
            Capsule().fill(dimmed ? Color.gray : look.displayTint)
                .frame(width: 4, height: 14)
                .offset(y: -24)
                .rotationEffect(.degrees(level * sweep - sweep / 2))
            Text("\(Int((level * 100).rounded()))")
                .font(.system(size: 18, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .opacity(dimmed ? 0.6 : 1)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let from = start ?? level
                    start = from
                    let moved = Double(value.translation.width - value.translation.height)
                    change(from + moved / 170)
                }
                .onEnded { _ in start = nil }
        )
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int((level * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(level + 0.06)
            case .decrement: change(level - 0.06)
            @unknown default: break
            }
        }
    }

    private var dots: some View {
        ZStack {
            ForEach(0..<28, id: \.self) { index in
                let place = Double(index) / 27
                Capsule()
                    .fill(place <= level && level > 0 && !dimmed ? accent : ink.opacity(0.2))
                    .frame(width: 2.5, height: 8)
                    .offset(y: -size / 2 + 5)
                    .rotationEffect(.degrees(place * sweep - sweep / 2))
            }
        }
    }
}
