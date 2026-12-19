import AppKit
import SwiftUI

final class TimerFeature: Feature {
    @Published private(set) var end: Date?
    @Published private(set) var pausedLeft: Double?     // seconds, while paused
    @Published var presets: [Int] {                     // minutes
        didSet { UserDefaults.standard.set(presets, forKey: "timerPresets") }
    }
    @Published var customMinutes: Int {
        didSet { UserDefaults.standard.set(customMinutes, forKey: "timerCustom") }
    }

    private(set) var startedAt = Date()
    private var elapsed: Double = 0         // before the pause
    private var ticker: Timer?
    private var alertNumber = 0

    init() {
        let saved = UserDefaults.standard.array(forKey: "timerPresets") as? [Int] ?? []
        presets = saved.count == 4 ? saved : [5, 15, 25, 50]
        customMinutes = max(UserDefaults.standard.integer(forKey: "timerCustom"), 0)
        super.init(id: "timer", name: "Timer", icon: "timer",
                   summary: "Countdown with a ring beside the notch", tint: .orange)
        if customMinutes == 0 { customMinutes = 10 }
    }

    override func stop() { cancel() }

    override func page() -> AnyView {
        AnyView(TimerPage(feature: self))
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(TimerOptions(feature: self))
    }

    func begin(minutes: Int) {
        startedAt = Date()
        run(until: Date().addingTimeInterval(Double(minutes) * 60))
    }

    func add(minutes: Int) {
        let extra = Double(minutes) * 60
        if let end {
            run(until: end.addingTimeInterval(extra))
        } else if let left = pausedLeft {
            pausedLeft = left + extra
            showPaused()
        }
    }

    func pause() {
        guard let end else { return }
        ticker?.invalidate()
        pausedLeft = max(end.timeIntervalSinceNow, 0)
        elapsed = Date().timeIntervalSince(startedAt)
        self.end = nil
        showPaused()
    }

    func resume() {
        guard let left = pausedLeft else { return }
        startedAt = Date().addingTimeInterval(-elapsed)
        pausedLeft = nil
        run(until: Date().addingTimeInterval(left))
    }

    func cancel() {
        ticker?.invalidate()
        ticker = nil
        end = nil
        pausedLeft = nil
        compact = nil
    }

    private func run(until date: Date) {
        alertNumber += 1
        end = date
        compact = CompactItem(icon: "timer", from: startedAt, until: date, priority: 50)
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    private func showPaused() {
        compact = CompactItem(icon: "pause.fill", text: clockText(pausedLeft ?? 0), priority: 50)
    }

    private func check() {
        guard let end, Date() >= end else { return }
        cancel()
        NSSound(named: "Glass")?.play()
        showPeek(Peek(title: "Time’s up"), seconds: 5)
        alertNumber += 1
        let mine = alertNumber
        compact = CompactItem(icon: "bell.fill", text: "Done", priority: 90)
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if mine == alertNumber { compact = nil }
        }
    }
}

struct TimerPage: View {
    @ObservedObject var feature: TimerFeature
    @Environment(\.accent) private var accent

    var body: some View {
        if feature.end != nil || feature.pausedLeft != nil {
            running
        } else {
            idle
        }
    }

    private var running: some View {
        HStack(spacing: 12) {
            if feature.end != nil {
                CircleButton(icon: "pause.fill", label: "Pause", tint: accent) { feature.pause() }
            } else {
                CircleButton(icon: "play.fill", label: "Resume", tint: accent) { feature.resume() }
            }
            CircleButton(icon: "xmark", label: "Stop", tint: nil) { feature.cancel() }
            PillButton(title: "+5 min") { feature.add(minutes: 5) }
                .frame(width: 76)
                .padding(.leading, 2)
            Spacer(minLength: 0)
            Group {
                if let end = feature.end {
                    CountdownText(end: end)
                } else {
                    Text(clockText(feature.pausedLeft ?? 0)).opacity(0.6)
                }
            }
            .font(.system(size: 50, weight: .light).monospacedDigit())
            .foregroundStyle(accent)
        }
    }

    private var idle: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ForEach(Array(feature.presets.enumerated()), id: \.offset) { pair in
                    PillButton(title: "\(pair.element) min") { feature.begin(minutes: pair.element) }
                }
            }
            HStack(spacing: 10) {
                RoundButton(icon: "minus", label: "Less time") {
                    feature.customMinutes = max(feature.customMinutes - 1, 1)
                }
                Text("\(feature.customMinutes) min")
                    .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .frame(width: 76)
                RoundButton(icon: "plus", label: "More time") {
                    feature.customMinutes = min(feature.customMinutes + 1, 600)
                }
                Spacer(minLength: 0)
                PillButton(title: "Start", filled: true) {
                    feature.begin(minutes: feature.customMinutes)
                }
                .frame(width: 104)
            }
        }
    }
}

struct TimerOptions: View {
    @ObservedObject var feature: TimerFeature

    var body: some View {
        ForEach(0..<4, id: \.self) { index in
            Stepper("Button \(index + 1): \(feature.presets[index]) min",
                    value: $feature.presets[index], in: 1...600)
        }
    }
}
