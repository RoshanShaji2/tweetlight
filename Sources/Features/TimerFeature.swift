// Timer, stopwatch and focus sessions. Turn the dial to set the time, even while it runs.

import AppKit
import SwiftUI

enum TimerMode: String, CaseIterable {
    case timer, stopwatch, focus

    var title: String {
        switch self {
        case .timer: return "Timer"
        case .stopwatch: return "Stopwatch"
        case .focus: return "Focus"
        }
    }
}

// What the countdown is counting. Timer and focus share one countdown.
enum CountdownKind {
    case timer, focus, rest

    var icon: String {
        switch self {
        case .timer: return "timer"
        case .focus: return "brain.head.profile"
        case .rest: return "cup.and.saucer.fill"
        }
    }
}

final class TimerFeature: Feature {
    static let sounds = ["Glass", "Hero", "Ping", "Purr", "Submarine", "Funk", "Pop", "Tink",
                         "Sosumi", "Blow", "Bottle", "Frog", "Morse", "Basso", "None"]

    // The countdown.
    @Published private(set) var end: Date?
    @Published private(set) var pausedLeft: Double?     // seconds, while paused
    @Published private(set) var kind = CountdownKind.timer
    @Published private(set) var total: Double = 0       // its full length, with any time added
    @Published private(set) var finished = false        // time's up, until you dismiss it
    @Published private(set) var round = 1               // focus rounds

    // The stopwatch.
    @Published private(set) var watchStarted: Date?
    @Published private(set) var watchBefore: Double = 0 // time counted before the last pause
    @Published private(set) var laps: [Double] = []     // newest first

    // Choices, kept between launches.
    @Published var mode: TimerMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "timerMode") }
    }
    @Published var chosen: Double {                      // seconds for the next timer
        didSet { UserDefaults.standard.set(chosen, forKey: "timerChosen") }
    }
    @Published var presets: [Int] {                     // minutes
        didSet { UserDefaults.standard.set(presets, forKey: "timerPresets") }
    }
    @Published var label: String {
        didSet { UserDefaults.standard.set(label, forKey: "timerLabel") }
    }
    @Published var sound: String {
        didSet { UserDefaults.standard.set(sound, forKey: "timerSound") }
    }
    @Published var focusMinutes: Int {
        didSet { UserDefaults.standard.set(focusMinutes, forKey: "focusMinutes") }
    }
    @Published var breakMinutes: Int {
        didSet { UserDefaults.standard.set(breakMinutes, forKey: "breakMinutes") }
    }
    @Published var longBreakMinutes: Int {
        didSet { UserDefaults.standard.set(longBreakMinutes, forKey: "longBreakMinutes") }
    }
    @Published var autoNext: Bool {
        didSet { UserDefaults.standard.set(autoNext, forKey: "focusAutoNext") }
    }

    private var ticker: Timer?
    private var watchTicker: Timer?
    private var alertNumber = 0
    private var alertUntil = Date.distantPast
    private var scrollSum: Double = 0
    private var turnBase: Double = 0
    private var turnSum: Double = 0
    private var lastTurnTarget: Double = 0

    init() {
        let defaults = UserDefaults.standard
        let saved = defaults.array(forKey: "timerPresets") as? [Int] ?? []
        presets = saved.count == 4 ? saved : [5, 15, 25, 50]
        let oldMinutes = defaults.integer(forKey: "timerCustom")
        let savedChosen = defaults.double(forKey: "timerChosen")
        chosen = savedChosen > 0 ? savedChosen : Double(oldMinutes > 0 ? oldMinutes : 10) * 60
        mode = TimerMode(rawValue: defaults.string(forKey: "timerMode") ?? "") ?? .timer
        label = defaults.string(forKey: "timerLabel") ?? ""
        sound = defaults.string(forKey: "timerSound") ?? "Glass"
        focusMinutes = defaults.integer(forKey: "focusMinutes") > 0 ? defaults.integer(forKey: "focusMinutes") : 25
        breakMinutes = defaults.integer(forKey: "breakMinutes") > 0 ? defaults.integer(forKey: "breakMinutes") : 5
        longBreakMinutes = defaults.integer(forKey: "longBreakMinutes") > 0
            ? defaults.integer(forKey: "longBreakMinutes") : 15
        autoNext = defaults.object(forKey: "focusAutoNext") as? Bool ?? true
        super.init(id: "timer", name: "Timer", icon: "timer",
                   summary: "Turn the dial to set it. Also a stopwatch and focus sessions", tint: .orange)
    }

    override func stop() {
        cancel()
        resetStopwatch()
    }

    override func page() -> AnyView {
        AnyView(TimerPage(feature: self))
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(TimerOptions(feature: self))
    }

    // MARK: Reading

    var isCounting: Bool { end != nil || pausedLeft != nil }
    var isTicking: Bool { end != nil }
    var watchRunning: Bool { watchStarted != nil }

    func left(at date: Date = Date()) -> Double {
        if let end { return max(end.timeIntervalSince(date), 0) }
        return pausedLeft ?? 0
    }

    func watchTime(at date: Date = Date()) -> Double {
        watchBefore + (watchStarted.map { date.timeIntervalSince($0) } ?? 0)
    }

    // MARK: Countdown

    func start(seconds: Double, kind next: CountdownKind) {
        finished = false
        alertUntil = .distantPast
        kind = next
        total = seconds
        pausedLeft = nil
        mode = next == .timer ? .timer : .focus
        run(until: Date().addingTimeInterval(seconds))
    }

    func startTimer() { start(seconds: chosen, kind: .timer) }

    func begin(minutes: Int) {
        chosen = Double(minutes) * 60
        startTimer()
    }

    func startFocus() {
        round = 1
        start(seconds: Double(focusMinutes) * 60, kind: .focus)
    }

    // Changes the time left, keeping the time already gone.
    func setLeft(_ seconds: Double) {
        let value = min(max(seconds, 5), 10 * 3600)
        let gone = max(total - left(), 0)
        total = gone + value
        if end != nil {
            run(until: Date().addingTimeInterval(value))
        } else if pausedLeft != nil {
            pausedLeft = value
            refreshCompact()
        }
    }

    func add(minutes: Int) {
        if finished {
            start(seconds: Double(minutes) * 60, kind: kind)
        } else {
            setLeft(left() + Double(minutes) * 60)
        }
    }

    func pause() {
        guard let end else { return }
        ticker?.invalidate()
        ticker = nil
        pausedLeft = max(end.timeIntervalSinceNow, 0)
        self.end = nil
        refreshCompact()
    }

    func resume() {
        guard let left = pausedLeft else { return }
        pausedLeft = nil
        run(until: Date().addingTimeInterval(left))
    }

    func cancel() {
        ticker?.invalidate()
        ticker = nil
        end = nil
        pausedLeft = nil
        finished = false
        alertUntil = .distantPast
        alertNumber += 1
        refreshCompact()
    }

    // Starts the same length again after time's up.
    func again() {
        start(seconds: total > 0 ? total : chosen, kind: kind)
    }

    func dismiss() {
        finished = false
        alertUntil = .distantPast
        alertNumber += 1
        refreshCompact()
    }

    // Ends this part of a focus session now and moves to the next.
    func skip() {
        guard isCounting else { return }
        ticker?.invalidate()
        ticker = nil
        end = nil
        pausedLeft = nil
        partEnded(playing: false)
    }

    private func run(until date: Date) {
        end = date
        refreshCompact()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    private func check() {
        guard let end, Date() >= end else { return }
        ticker?.invalidate()
        ticker = nil
        self.end = nil
        partEnded(playing: true)
    }

    private func partEnded(playing: Bool) {
        if playing && sound != "None" { NSSound(named: NSSound.Name(sound))?.play() }
        switch kind {
        case .timer:
            finished = true
            showPeek(Peek(title: "Time’s up", subtitle: label), seconds: 6)
            alert(CompactItem(icon: "bell.fill", text: "Done", priority: 90))
        case .focus:
            let long = round % 4 == 0
            showPeek(Peek(title: "Focus done", subtitle: long ? "Time for a long break" : "Time for a break"))
            next(.rest, minutes: long ? longBreakMinutes : breakMinutes)
        case .rest:
            round += 1
            showPeek(Peek(title: "Break over", subtitle: "Round \(round)"))
            next(.focus, minutes: focusMinutes)
        }
    }

    // The next part of a focus session starts by itself, or waits for you.
    private func next(_ part: CountdownKind, minutes: Int) {
        if autoNext {
            start(seconds: Double(minutes) * 60, kind: part)
        } else {
            kind = part
            total = Double(minutes) * 60
            pausedLeft = total
            refreshCompact()
        }
    }

    // MARK: Stopwatch

    func toggleStopwatch() {
        if let started = watchStarted {
            watchBefore += Date().timeIntervalSince(started)
            watchStarted = nil
            watchTicker?.invalidate()
            watchTicker = nil
        } else {
            watchStarted = Date()
            watchTicker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refreshCompact() }
            }
        }
        refreshCompact()
    }

    func lap() {
        guard watchRunning else { return }
        laps = Array(([watchTime()] + laps).prefix(50))
    }

    func resetStopwatch() {
        watchTicker?.invalidate()
        watchTicker = nil
        watchStarted = nil
        watchBefore = 0
        laps = []
        refreshCompact()
    }

    // MARK: Beside the notch

    private func refreshCompact() {
        guard Date() >= alertUntil else { return }
        var next: CompactItem?
        if let end {
            next = CompactItem(icon: kind.icon, from: end.addingTimeInterval(-total), until: end, priority: 50)
        } else if let paused = pausedLeft {
            next = CompactItem(icon: "pause.fill", text: clockText(paused), priority: 50)
        } else if watchRunning || watchBefore > 0 {
            next = CompactItem(icon: watchRunning ? "stopwatch" : "pause.fill",
                               text: watchText(watchTime(), tenths: false), priority: 48)
        }
        if compact != next { compact = next }
    }

    private func alert(_ item: CompactItem) {
        alertNumber += 1
        let mine = alertNumber
        alertUntil = Date().addingTimeInterval(8)
        compact = item
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard mine == alertNumber else { return }
            alertUntil = .distantPast
            refreshCompact()
        }
    }

    // MARK: The dial and scrolling

    // One step of the scroll wheel or trackpad, over the left side of the page.
    override func scrolled(up amount: Double, onLeft: Bool) {
        guard onLeft, mode != .stopwatch else { return }
        scrollSum += amount
        let steps = Int(scrollSum / 12)
        guard steps != 0 else { return }
        scrollSum -= Double(steps) * 12
        nudge(minutes: steps)
    }

    func nudge(minutes: Int) {
        guard !finished else { return }
        let change = Double(minutes) * 60
        if isCounting {
            setLeft(left() + change)
        } else if mode == .timer {
            chosen = min(max(chosen + change, 60), 10 * 3600)
        } else if mode == .focus {
            focusMinutes = min(max(focusMinutes + minutes, 5), 120)
        }
        click()
    }

    private var dialValue: Double {
        if isCounting { return left() }
        return mode == .focus ? Double(focusMinutes) * 60 : chosen
    }

    func beginTurn() {
        turnSum = 0
        turnBase = dialValue
        lastTurnTarget = (turnBase / 60).rounded() * 60
    }

    // One full turn of the dial is an hour. It moves in whole minutes.
    func turn(by seconds: Double) {
        guard mode != .stopwatch, !finished else { return }
        turnSum += seconds
        let target = ((turnBase + turnSum) / 60).rounded() * 60
        guard target != lastTurnTarget else { return }
        lastTurnTarget = target
        if isCounting {
            setLeft(max(target, 60))
        } else if mode == .timer {
            chosen = min(max(target, 60), 10 * 3600)
        } else {
            focusMinutes = Int(min(max(target, 300), 7200) / 60)
        }
        click()
    }

    private func click() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    func playSound() {
        guard sound != "None" else { return }
        NSSound(named: NSSound.Name(sound))?.play()
    }
}

func watchText(_ seconds: Double, tenths: Bool) -> String {
    let time = max(seconds, 0)
    let whole = Int(time)
    let hours = whole / 3600
    let minutes = whole % 3600 / 60
    let secs = whole % 60
    let base = hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs)
        : String(format: "%d:%02d", minutes, secs)
    return tenths ? base + String(format: ".%d", Int((time - Double(whole)) * 10)) : base
}

// MARK: - The page

struct TimerPage: View {
    @ObservedObject var feature: TimerFeature
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 18) {
            TimerDial(feature: feature)
            VStack(alignment: .leading, spacing: 6) {
                modes
                switch feature.mode {
                case .timer: timerSide
                case .stopwatch: stopwatchSide
                case .focus: focusSide
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    // Timer and focus share the countdown, so one waits while the other runs.
    private var modes: some View {
        HStack(spacing: 4) {
            ForEach(TimerMode.allCases, id: \.self) { mode in
                let busy = feature.isCounting || feature.finished
                let blocked = busy && (mode == .timer ? feature.kind != .timer
                                       : mode == .focus ? feature.kind == .timer : false)
                ModeChip(title: mode.title, isOn: feature.mode == mode) { feature.mode = mode }
                    .disabled(blocked)
                    .opacity(blocked ? 0.35 : 1)
            }
        }
    }

    private func bigTime(_ text: String, dim: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 34, weight: .light).monospacedDigit())
            .foregroundStyle(accent)
            .opacity(dim ? 0.6 : 1)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .opacity(0.65)
            .lineLimit(1)
    }

    // MARK: Timer

    @ViewBuilder
    private var timerSide: some View {
        if feature.finished {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                bigTime("Time’s up")
                if !feature.label.isEmpty { note(feature.label) }
            }
            HStack(spacing: 6) {
                PillButton(title: "+1 min") { feature.add(minutes: 1) }.frame(width: 66)
                PillButton(title: "+5 min") { feature.add(minutes: 5) }.frame(width: 66)
                PillButton(title: "Again") { feature.again() }.frame(width: 66)
                PillButton(title: "Done", filled: true) { feature.dismiss() }.frame(width: 70)
            }
        } else if feature.isCounting {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let end = feature.end {
                    CountdownText(end: end)
                        .font(.system(size: 34, weight: .light).monospacedDigit())
                        .foregroundStyle(accent)
                } else {
                    bigTime(clockText(feature.pausedLeft ?? 0), dim: true)
                }
                if !feature.label.isEmpty { note(feature.label) }
            }
            runningButtons(skips: false)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                bigTime(clockText(feature.chosen))
                note("Turn the dial or scroll")
            }
            HStack(spacing: 6) {
                ForEach(Array(feature.presets.enumerated()), id: \.offset) { pair in
                    PillButton(title: "\(pair.element)m") { feature.begin(minutes: pair.element) }
                        .frame(width: 50)
                }
                Spacer(minLength: 0)
                PillButton(title: "Start", filled: true) { feature.startTimer() }
                    .frame(width: 76)
            }
        }
    }

    private func runningButtons(skips: Bool) -> some View {
        HStack(spacing: 6) {
            if feature.isTicking {
                RoundButton(icon: "pause.fill", label: "Pause") { feature.pause() }
            } else {
                RoundButton(icon: "play.fill", label: "Resume") { feature.resume() }
            }
            RoundButton(icon: "xmark", label: "Stop") { feature.cancel() }
            if skips {
                PillButton(title: "Skip") { feature.skip() }.frame(width: 64)
            } else {
                PillButton(title: "+1 min") { feature.add(minutes: 1) }.frame(width: 66)
                PillButton(title: "+5 min") { feature.add(minutes: 5) }.frame(width: 66)
            }
        }
    }

    // MARK: Stopwatch

    @ViewBuilder
    private var stopwatchSide: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            TimelineView(.animation(minimumInterval: 0.1, paused: !feature.watchRunning)) { context in
                bigTime(watchText(feature.watchTime(at: context.date), tenths: true),
                        dim: !feature.watchRunning && feature.watchBefore > 0)
            }
            if let last = feature.laps.first {
                note("Lap \(feature.laps.count)  \(watchText(last, tenths: true))")
            }
        }
        HStack(spacing: 6) {
            RoundButton(icon: feature.watchRunning ? "pause.fill" : "play.fill",
                        label: feature.watchRunning ? "Pause" : "Start") { feature.toggleStopwatch() }
            PillButton(title: "Lap") { feature.lap() }
                .frame(width: 60)
                .disabled(!feature.watchRunning)
                .opacity(feature.watchRunning ? 1 : 0.4)
            PillButton(title: "Reset") { feature.resetStopwatch() }
                .frame(width: 66)
                .disabled(feature.watchRunning || feature.watchBefore == 0)
                .opacity(feature.watchRunning || feature.watchBefore == 0 ? 0.4 : 1)
        }
    }

    // MARK: Focus

    @ViewBuilder
    private var focusSide: some View {
        if feature.isCounting && feature.kind != .timer {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let end = feature.end {
                    CountdownText(end: end)
                        .font(.system(size: 34, weight: .light).monospacedDigit())
                        .foregroundStyle(accent)
                } else {
                    bigTime(clockText(feature.pausedLeft ?? 0), dim: true)
                }
                note(feature.kind == .focus ? "Focus · round \(feature.round)" : "Break · round \(feature.round)")
            }
            runningButtons(skips: true)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                bigTime("\(feature.focusMinutes) min")
                note("then a \(feature.breakMinutes) min break")
            }
            HStack(spacing: 6) {
                note("Long break after 4 rounds")
                Spacer(minLength: 0)
                PillButton(title: "Start Focus", filled: true) { feature.startFocus() }
                    .frame(width: 110)
            }
        }
    }
}

struct ModeChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent
    @Environment(\.onAccent) private var onAccent

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(isOn ? onAccent : ink.opacity(0.75))
                .background(Capsule().fill(isOn ? accent : ink.opacity(0.1)))
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - The dial

// Drag around it to set the time: one turn is an hour. The middle starts and pauses.
struct TimerDial: View {
    @ObservedObject var feature: TimerFeature
    var size: CGFloat = 112
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink
    @Environment(\.onAccent) private var onAccent
    @State private var lastAngle: Double?

    private var moving: Bool { feature.isTicking || (feature.mode == .stopwatch && feature.watchRunning) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !moving)) { context in
            face(at: context.date)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(turning)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(feature.mode == .stopwatch ? "Stopwatch" : "Timer dial")
        .accessibilityValue(feature.mode == .stopwatch ? watchText(feature.watchTime(), tenths: false)
                            : clockText(feature.isCounting ? feature.left() : feature.chosen))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: feature.nudge(minutes: 1)
            case .decrement: feature.nudge(minutes: -1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Start or pause") { centerPressed() }
    }

    // How far round the ring is filled.
    private func progress(at date: Date) -> Double {
        if feature.mode == .stopwatch {
            return feature.watchTime(at: date).truncatingRemainder(dividingBy: 60) / 60
        }
        if feature.finished { return 1 }
        if feature.isCounting && (feature.mode == .focus) == (feature.kind != .timer) {
            return feature.total > 0 ? feature.left(at: date) / feature.total : 0
        }
        let seconds = feature.mode == .focus ? Double(feature.focusMinutes) * 60 : feature.chosen
        let turns = seconds / 3600
        let part = turns - turns.rounded(.down)
        return part == 0 && seconds > 0 ? 1 : part
    }

    private func face(at date: Date) -> some View {
        let fill = min(max(progress(at: date), 0), 1)
        let radius = (size - 30) / 2
        let angle = Angle.degrees(fill * 360)
        return ZStack {
            Canvas { context, area in
                let middle = CGPoint(x: area.width / 2, y: area.height / 2)
                let outer = area.width / 2 - 2
                for index in 0..<60 {
                    let turn = Double(index) / 60 * 2 * .pi
                    let long = index % 5 == 0
                    let inner = outer - (long ? 7 : 4)
                    var tick = Path()
                    tick.move(to: CGPoint(x: middle.x + sin(turn) * inner, y: middle.y - cos(turn) * inner))
                    tick.addLine(to: CGPoint(x: middle.x + sin(turn) * outer, y: middle.y - cos(turn) * outer))
                    context.stroke(tick, with: .color(ink.opacity(long ? 0.5 : 0.2)), lineWidth: long ? 1.6 : 1)
                }
            }
            Circle()
                .stroke(ink.opacity(0.12), lineWidth: 7)
                .frame(width: radius * 2, height: radius * 2)
            Circle()
                .trim(from: 0, to: fill)
                .stroke(accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: radius * 2, height: radius * 2)
            if feature.mode != .stopwatch && !feature.finished {
                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .overlay(Circle().stroke(accent, lineWidth: 3))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(x: sin(angle.radians) * radius, y: -cos(angle.radians) * radius)
            }
            Button(action: centerPressed) {
                Image(systemName: centerIcon)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(centerFilled ? onAccent : ink)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(centerFilled ? accent : ink.opacity(0.14)))
            }
            .buttonStyle(IslandButtonStyle(lifts: true))
        }
    }

    private var centerIcon: String {
        switch feature.mode {
        case .stopwatch:
            return feature.watchRunning ? "pause.fill" : "play.fill"
        case .timer, .focus:
            if feature.finished { return "checkmark" }
            if feature.isTicking { return "pause.fill" }
            return "play.fill"
        }
    }

    private var centerFilled: Bool {
        feature.mode == .stopwatch ? !feature.watchRunning : !feature.isTicking
    }

    private func centerPressed() {
        switch feature.mode {
        case .stopwatch:
            feature.toggleStopwatch()
        case .timer, .focus:
            if feature.finished {
                feature.dismiss()
            } else if feature.isTicking {
                feature.pause()
            } else if feature.pausedLeft != nil {
                feature.resume()
            } else if feature.mode == .timer {
                feature.startTimer()
            } else {
                feature.startFocus()
            }
        }
    }

    private var turning: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { drag in
                let across = drag.location.x - size / 2
                let down = drag.location.y - size / 2
                // Near the middle the angle jumps about, so it is ignored there.
                guard hypot(across, down) > size * 0.22 else {
                    lastAngle = nil
                    return
                }
                let angle = atan2(Double(across), Double(-down))     // 0 at the top, clockwise
                if let last = lastAngle {
                    var change = angle - last
                    if change > .pi { change -= 2 * .pi }
                    if change < -.pi { change += 2 * .pi }
                    feature.turn(by: change / (2 * .pi) * 3600)
                } else {
                    feature.beginTurn()
                }
                lastAngle = angle
            }
            .onEnded { _ in lastAngle = nil }
    }
}

// MARK: - Options

struct TimerOptions: View {
    @ObservedObject var feature: TimerFeature

    var body: some View {
        TextField("Label", text: $feature.label, prompt: Text("Shown when time’s up, like Pasta"))
        HStack {
            Picker("Sound", selection: $feature.sound) {
                ForEach(TimerFeature.sounds, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Button {
                feature.playSound()
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play the sound")
            .disabled(feature.sound == "None")
        }
        ForEach(0..<4, id: \.self) { index in
            Stepper("Button \(index + 1): \(feature.presets[index]) min",
                    value: $feature.presets[index], in: 1...600)
        }
        Stepper("Focus: \(feature.focusMinutes) min", value: $feature.focusMinutes, in: 5...120, step: 5)
        Stepper("Break: \(feature.breakMinutes) min", value: $feature.breakMinutes, in: 1...30)
        Stepper("Long break: \(feature.longBreakMinutes) min", value: $feature.longBreakMinutes, in: 5...60, step: 5)
        Toggle("Start the next focus or break by itself", isOn: $feature.autoNext)
    }
}
