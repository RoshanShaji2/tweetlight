// Shows brightness and volume on the island instead of the grey macOS box.
// It needs Accessibility permission, which lets it catch the brightness and volume keys.
// Only those keys are looked at: the system sends them apart from typing.

import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI

// The built-in screen's brightness. macOS has no public way to set it, so this uses
// the system library the brightness keys use. Without it the keys are left to macOS.
enum Brightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getter: Getter? = library
        .flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: Getter.self) }
    private static let setter: Setter? = library
        .flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: Setter.self) }

    static var builtInDisplay: CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func level() -> Double? {
        guard let getter, let display = builtInDisplay else { return nil }
        var value = Float(0)
        return getter(display, &value) == 0 ? Double(value) : nil
    }

    @discardableResult
    static func set(_ level: Double) -> Bool {
        guard let setter, let display = builtInDisplay else { return false }
        return setter(display, Float(min(max(level, 0), 1))) == 0
    }
}

// Catches the media keys before macOS shows its own box.
@MainActor
final class MediaKeys {
    enum Key { case volumeUp, volumeDown, mute, brightnessUp, brightnessDown, lightUp, lightDown, lightToggle }

    // Returns true when the key was dealt with, so macOS doesn't act on it too.
    var handle: (Key, _ fine: Bool) -> Bool = { _, _ in false }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var taken: Set<Int> = []        // keys whose press was handled, so their release is too

    var isRunning: Bool { tap != nil }

    nonisolated init() {}

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        guard AXIsProcessTrusted() else { return false }
        let systemDefined = CGEventMask(1) << 14
        guard let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: systemDefined,
                                           callback: mediaKeyCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = made
        let loop = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, made, 0)
        source = loop
        CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes)
        CGEvent.tapEnable(tap: made, enable: true)
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        taken = []
    }

    fileprivate func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == 14, let key = NSEvent(cgEvent: event), key.subtype.rawValue == 8 else { return false }
        let data = key.data1
        let code = (data & 0xFFFF_0000) >> 16
        let isDown = ((data & 0xFF00) >> 8) == 0x0A
        let which: Key
        switch code {
        case 0: which = .volumeUp
        case 1: which = .volumeDown
        case 2: which = .brightnessUp
        case 3: which = .brightnessDown
        case 7: which = .mute
        case 21: which = .lightUp       // keyboard light keys, on keyboards that have them
        case 22: which = .lightDown
        case 23: which = .lightToggle
        default: return false
        }
        guard isDown else { return taken.remove(code) != nil }
        let flags = key.modifierFlags
        if handle(which, flags.contains(.option) && flags.contains(.shift)) {
            taken.insert(code)
            return true
        }
        return false
    }
}

// The tap runs on the main run loop, so it is already on the main thread.
private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              info: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let info else { return Unmanaged.passUnretained(event) }
    let keys = Unmanaged<MediaKeys>.fromOpaque(info).takeUnretainedValue()
    let handled = MainActor.assumeIsolated { keys.receive(type, event) }
    return handled ? nil : Unmanaged.passUnretained(event)
}

final class KeysFeature: Feature {
    @Published private(set) var allowed = AXIsProcessTrusted()
    @Published private(set) var hasBrightness = Brightness.level() != nil

    private let keys = MediaKeys()
    private var checker: Timer?
    private var alertNumber = 0
    private var keysBeforeOff = 0.5

    init() {
        super.init(id: "keys", name: "Brightness and Volume on the Notch", icon: "sun.max.fill",
                   summary: "The island shows brightness and volume instead of the grey macOS box",
                   tint: .yellow, onByDefault: false)
        keys.handle = { [weak self] key, fine in self?.press(key, fine: fine) ?? false }
    }

    override var hasPage: Bool { false }
    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(KeysOptions(feature: self))
    }

    override func start() {
        if !keys.start() && !allowed { askForPermission() }
        // Picks up permission given later, or taken away.
        checker = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    override func stop() {
        checker?.invalidate()
        checker = nil
        keys.stop()
    }

    private func check() {
        let trusted = AXIsProcessTrusted()
        if trusted != allowed { allowed = trusted }
        if trusted { keys.start() } else if keys.isRunning { keys.stop() }
    }

    func askForPermission() {
        let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        allowed = AXIsProcessTrustedWithOptions(prompt)
    }

    func openPermissionSettings() {
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    // MARK: Keys

    private func press(_ key: MediaKeys.Key, fine: Bool) -> Bool {
        let size = fine ? 1.0 / 64 : 1.0 / 16
        switch key {
        case .brightnessUp, .brightnessDown:
            guard let now = Brightness.level() else { return false }
            let next = stepped(now, up: key == .brightnessUp, size: size)
            guard Brightness.set(next) else { return false }
            show(CompactItem(icon: next < 0.01 ? "sun.min" : "sun.max.fill", level: next,
                             priority: 75, bubble: false))
            return true
        case .lightUp, .lightDown, .lightToggle:
            guard let now = KeyboardLight.level() else { return false }
            var next = now
            if key == .lightToggle {
                if now > 0.01 { keysBeforeOff = now; next = 0 } else { next = max(keysBeforeOff, 0.3) }
            } else {
                next = stepped(now, up: key == .lightUp, size: size)
            }
            guard KeyboardLight.set(next) else { return false }
            show(CompactItem(icon: next < 0.01 ? "light.min" : "light.max", level: next,
                             priority: 75, bubble: false))
            return true
        case .volumeUp, .volumeDown, .mute:
            guard let device = AudioOutput.current(), let now = AudioOutput.volume(of: device) else { return false }
            var muted = AudioOutput.isMuted(device)
            var level = now
            if key == .mute {
                muted.toggle()
                AudioOutput.setMuted(muted, of: device)
            } else {
                level = stepped(now, up: key == .volumeUp, size: size)
                if muted && key == .volumeUp {
                    muted = false
                    AudioOutput.setMuted(false, of: device)
                }
                AudioOutput.setVolume(level, of: device)
            }
            let silent = muted || level < 0.001
            let icon = silent ? "speaker.slash.fill"
                : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
            show(CompactItem(icon: icon, level: silent ? 0 : level, priority: 75, bubble: false))
            return true
        }
    }

    // Moves to the next whole step, like macOS does.
    private func stepped(_ value: Double, up: Bool, size: Double) -> Double {
        let position = value / size
        let next = up ? (position + 0.001).rounded(.down) + 1 : (position - 0.001).rounded(.up) - 1
        return min(max(next * size, 0), 1)
    }

    private func show(_ item: CompactItem) {
        alertNumber += 1
        let mine = alertNumber
        compact = item
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if mine == alertNumber { compact = nil }
        }
    }
}

struct KeysOptions: View {
    @ObservedObject var feature: KeysFeature

    var body: some View {
        LabeledContent("Accessibility") {
            HStack(spacing: 10) {
                Text(feature.allowed ? "Allowed" : "Not allowed yet").foregroundStyle(.secondary)
                if !feature.allowed {
                    Button("Allow…") {
                        feature.askForPermission()
                        feature.openPermissionSettings()
                    }
                }
            }
        }
        LabeledContent("Brightness", value: feature.hasBrightness ? "Built-in screen" : "Not available here")
        Text("Hold Option and Shift for smaller steps. After you rebuild Tweetlight, macOS may need you to switch it off and on again in Accessibility.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}
