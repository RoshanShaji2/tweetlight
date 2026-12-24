// Screen brightness and the keyboard light, with sliders in the island.

import AppKit
import ObjectiveC
import SwiftUI

// The keyboard backlight. macOS has no public way to change it, so this uses the system
// library Control Centre uses. If that is missing, the control hides itself.
enum KeyboardLight {
    private static let client: NSObject? = {
        guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework"),
              bundle.load(),
              let kind = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return kind.init()
    }()

    private static var keyboard: UInt64? {
        guard let client else { return nil }
        let pick = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard client.responds(to: pick),
              let list = client.perform(pick)?.takeUnretainedValue() as? [NSNumber],
              let first = list.first else { return nil }
        return first.uint64Value
    }

    private static func method(_ name: String) -> (NSObject, Selector, IMP, UInt64)? {
        guard let client, let id = keyboard else { return nil }
        let pick = NSSelectorFromString(name)
        guard let found = class_getInstanceMethod(type(of: client), pick) else { return nil }
        return (client, pick, method_getImplementation(found), id)
    }

    static func level() -> Double? {
        typealias Read = @convention(c) (AnyObject, Selector, UInt64) -> Float
        guard let found = method("brightnessForKeyboard:") else { return nil }
        let (client, pick, code, id) = found
        return Double(unsafeBitCast(code, to: Read.self)(client, pick, id))
    }

    @discardableResult
    static func set(_ level: Double) -> Bool {
        typealias Write = @convention(c) (AnyObject, Selector, Float, UInt64) -> Void
        guard let found = method("setBrightness:forKeyboard:") else { return false }
        let (client, pick, code, id) = found
        unsafeBitCast(code, to: Write.self)(client, pick, Float(min(max(level, 0), 1)), id)
        return true
    }

    // Whether the light follows the room's light by itself.
    static func isAutomatic() -> Bool? {
        typealias Read = @convention(c) (AnyObject, Selector, UInt64) -> Bool
        guard let found = method("isAutoBrightnessEnabledForKeyboard:") else { return nil }
        let (client, pick, code, id) = found
        return unsafeBitCast(code, to: Read.self)(client, pick, id)
    }

    static func setAutomatic(_ on: Bool) {
        typealias Write = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Void
        guard let found = method("enableAutoBrightness:forKeyboard:") else { return }
        let (client, pick, code, id) = found
        unsafeBitCast(code, to: Write.self)(client, pick, on, id)
    }
}

// Three looks for the tab, chosen in Appearance > Lights or by right-clicking it.
enum LightStyle: String, Codable, CaseIterable {
    case bars, tall, rings

    var title: String {
        switch self {
        case .bars: return "Bars"
        case .tall: return "iPhone"
        case .rings: return "Rings"
        }
    }

    var summary: String {
        switch self {
        case .bars: return "Thick bars, like Control Centre on a Mac"
        case .tall: return "Tall sliders and round buttons, like an iPhone"
        case .rings: return "Rings you turn, like the timer dial"
        }
    }
}

final class LightsFeature: Feature {
    // Changes the style from the island itself. Filled in by AppDelegate.
    static var chooseStyle: (LightStyle) -> Void = { _ in }

    @Published private(set) var screen: Double?
    @Published private(set) var keys: Double?
    @Published private(set) var keysAutomatic: Bool?

    private var ticker: Timer?
    private var changedAt = Date.distantPast
    private var keysBeforeOff = 0.5

    init() {
        super.init(id: "lights", name: "Brightness and Keyboard Light", icon: "sun.max.fill",
                   summary: "Sliders for the screen brightness and the keyboard light", tint: .yellow)
    }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(LightsPage(feature: self))
    }

    // Follows changes made with the keys or Control Centre while you look.
    override func islandOpened() {
        read()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.read() }
        }
    }

    override func islandClosed() {
        ticker?.invalidate()
        ticker = nil
    }

    override func stop() { islandClosed() }

    private func read() {
        // Not while you are dragging a slider, or it would jump back.
        guard Date().timeIntervalSince(changedAt) > 1.5 else { return }
        let nextScreen = Brightness.level()
        let nextKeys = KeyboardLight.level()
        let nextAutomatic = KeyboardLight.isAutomatic()
        if nextScreen != screen { screen = nextScreen }
        if nextKeys != keys { keys = nextKeys }
        if nextAutomatic != keysAutomatic { keysAutomatic = nextAutomatic }
    }

    func setScreen(_ level: Double) {
        changedAt = Date()
        if Brightness.set(level) { screen = min(max(level, 0), 1) }
    }

    func setKeys(_ level: Double) {
        changedAt = Date()
        if KeyboardLight.set(level) { keys = min(max(level, 0), 1) }
    }

    func toggleKeys() {
        guard let now = keys else { return }
        if now > 0.01 {
            keysBeforeOff = now
            setKeys(0)
        } else {
            setKeys(max(keysBeforeOff, 0.3))
        }
    }

    func setKeysAutomatic(_ on: Bool) {
        changedAt = Date()
        KeyboardLight.setAutomatic(on)
        keysAutomatic = KeyboardLight.isAutomatic()
    }

    func preset(screen newScreen: Double, keys newKeys: Double?) {
        setScreen(newScreen)
        if let newKeys { setKeys(newKeys) }
    }
}

// MARK: - The page

struct LightsPage: View {
    @ObservedObject var feature: LightsFeature
    @Environment(\.look) private var look

    var body: some View {
        LightsBody(style: look.lightStyle, screen: feature.screen, keys: feature.keys,
                   automatic: feature.keysAutomatic, actions: LightActions(feature: feature))
            .contextMenu {
                ForEach(LightStyle.allCases, id: \.self) { style in
                    Button(style.title) { LightsFeature.chooseStyle(style) }
                }
            }
    }
}

// What the controls do. Empty in the Settings gallery, where nothing should change.
struct LightActions {
    var setScreen: (Double) -> Void = { _ in }
    var setKeys: (Double) -> Void = { _ in }
    var preset: (Double, Double?) -> Void = { _, _ in }
    var toggleKeys: () -> Void = {}
    var setAutomatic: (Bool) -> Void = { _ in }
}

extension LightActions {
    @MainActor
    init(feature: LightsFeature) {
        setScreen = { feature.setScreen($0) }
        setKeys = { feature.setKeys($0) }
        preset = { feature.preset(screen: $0, keys: $1) }
        toggleKeys = { feature.toggleKeys() }
        setAutomatic = { feature.setKeysAutomatic($0) }
    }
}

struct LightsBody: View {
    var style: LightStyle
    var screen: Double?
    var keys: Double?
    var automatic: Bool?
    var actions: LightActions

    var body: some View {
        switch style {
        case .bars: bars
        case .tall: tall
        case .rings: rings
        }
    }

    private struct Choice: Identifiable {
        var id: String { title }
        var title: String
        var icon: String
        var isOn = false
        var run: () -> Void
    }

    private var choices: [Choice] {
        var list = [
            Choice(title: "Night", icon: "moon.fill") { actions.preset(0.25, 0) },
            Choice(title: "Day", icon: "sun.min.fill") { actions.preset(0.75, nil) },
            Choice(title: "Full", icon: "sun.max.fill") { actions.preset(1, 1) }
        ]
        if let keys {
            let lit = keys > 0.01
            list.append(Choice(title: lit ? "Keys off" : "Keys on", icon: lit ? "light.min" : "light.max",
                               run: actions.toggleKeys))
        }
        if let automatic {
            list.append(Choice(title: "Auto keys", icon: "lightbulb.fill", isOn: automatic) {
                actions.setAutomatic(!automatic)
            })
        }
        return list
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).opacity(0.65)
    }

    // MARK: A. Bars

    private var bars: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let screen {
                ThickBar(title: "Screen brightness", icon: "sun.max.fill", value: screen, change: actions.setScreen)
            } else {
                note("Screen brightness works on the built-in screen.").frame(height: 34)
            }
            if let keys {
                ThickBar(title: "Keyboard light", icon: "light.max", value: keys, change: actions.setKeys)
            } else {
                note("This Mac’s keyboard light can’t be changed here.").frame(height: 34)
            }
            HStack(spacing: 6) {
                ForEach(choices) { choice in
                    ModeChip(title: choice.title, isOn: choice.isOn, action: choice.run)
                }
            }
        }
        .padding(.horizontal, 6)
    }

    // MARK: B. iPhone

    private var tall: some View {
        HStack(spacing: 12) {
            if let screen {
                TallBar(title: "Screen brightness", icon: "sun.max.fill", value: screen, change: actions.setScreen)
            }
            if let keys {
                TallBar(title: "Keyboard light", icon: "light.max", value: keys, change: actions.setKeys)
            }
            if screen == nil && keys == nil {
                note("Brightness works on the built-in screen.")
            }
            Spacer(minLength: 4)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 6), count: 3), spacing: 6) {
                ForEach(choices) { choice in
                    RoundChoice(title: choice.title, icon: choice.icon, isOn: choice.isOn, action: choice.run)
                }
            }
            .frame(width: 186)
        }
        .padding(.horizontal, 6)
    }

    // MARK: C. Rings

    private var rings: some View {
        HStack(spacing: 18) {
            if let screen {
                LightRing(title: "Screen brightness", icon: "sun.max.fill", value: screen, change: actions.setScreen)
            }
            if let keys {
                LightRing(title: "Keyboard light", icon: "light.max", value: keys, change: actions.setKeys)
            }
            if screen == nil && keys == nil {
                note("Brightness works on the built-in screen.")
            }
            Spacer(minLength: 0)
            LazyVGrid(columns: [GridItem(.fixed(82), spacing: 6), GridItem(.fixed(82), spacing: 6)],
                      alignment: .leading, spacing: 6) {
                ForEach(choices) { choice in
                    ModeChip(title: choice.title, isOn: choice.isOn, action: choice.run)
                }
            }
            .frame(width: 170)
        }
        .padding(.horizontal, 6)
    }
}

// Lets a control be changed by keyboard and VoiceOver as well.
private extension View {
    func adjustable(_ title: String, _ value: Double, _ change: @escaping (Double) -> Void) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue("\(Int((value * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: change(min(value + 1.0 / 16, 1))
                case .decrement: change(max(value - 1.0 / 16, 0))
                @unknown default: break
                }
            }
    }
}

private func clamped(_ value: Double) -> Double { min(max(value, 0), 1) }

// A. A thick bar with its icon inside the fill and the percentage at the end.
struct ThickBar: View {
    var title: String
    var icon: String
    var value: Double
    var change: (Double) -> Void
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink
    @Environment(\.onAccent) private var onAccent

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width * CGFloat(value), 34)
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.14))
                Capsule().fill(accent).frame(width: width)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(onAccent)
                    .padding(.leading, 10)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 12)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                change(clamped(Double(drag.location.x / max(proxy.size.width, 1))))
            })
        }
        .frame(height: 34)
        .adjustable(title, value, change)
    }
}

// B. A tall rounded slider that fills from the bottom, with its icon at the foot.
struct TallBar: View {
    var title: String
    var icon: String
    var value: Double
    var change: (Double) -> Void
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink
    @Environment(\.onAccent) private var onAccent

    var body: some View {
        GeometryReader { proxy in
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            ZStack(alignment: .bottom) {
                shape.fill(ink.opacity(0.14))
                Rectangle().fill(accent).frame(height: proxy.size.height * CGFloat(value))
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(value > 0.18 ? onAccent : ink)
                    .padding(.bottom, 10)
            }
            .clipShape(shape)
            .contentShape(shape)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                change(clamped(1 - Double(drag.location.y / max(proxy.size.height, 1))))
            })
        }
        .frame(width: 48, height: 112)
        .help("\(title): \(Int((value * 100).rounded()))%")
        .adjustable(title, value, change)
    }
}

// B. A round button with a small label under it, like Control Centre on an iPhone.
struct RoundChoice: View {
    var title: String
    var icon: String
    var isOn: Bool
    var action: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink
    @Environment(\.onAccent) private var onAccent

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? onAccent : ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(isOn ? accent : ink.opacity(0.14)))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .opacity(0.8)
            }
            .frame(width: 58)
        }
        .buttonStyle(IslandButtonStyle(lifts: true))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// C. A ring: drag around it to set the level, from the top clockwise.
struct LightRing: View {
    var title: String
    var icon: String
    var value: Double
    var change: (Double) -> Void
    var size: CGFloat = 96
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink

    var body: some View {
        ZStack {
            Circle().stroke(ink.opacity(0.14), lineWidth: 8).padding(6)
            Circle()
                .trim(from: 0, to: CGFloat(max(value, 0.001)))
                .stroke(accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(6)
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(accent)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            let across = Double(drag.location.x - size / 2)
            let down = Double(drag.location.y - size / 2)
            guard hypot(across, down) > Double(size) * 0.2 else { return }
            var turn = atan2(across, -down) / (2 * .pi)          // 0 at the top, clockwise
            if turn < 0 { turn += 1 }
            // Don't jump from full to empty when passing the top.
            if abs(turn - value) > 0.5 { turn = value > 0.5 ? 1 : 0 }
            change(clamped(turn))
        })
        .help(title)
        .adjustable(title, value, change)
    }
}
