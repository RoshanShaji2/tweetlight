// Battery level at the top right, and a short alert when you plug in,
// unplug or run low.

import Foundation
import IOKit.ps
import SwiftUI

final class BatteryFeature: Feature {
    @Published var lowLevel: Double {       // percent
        didSet { UserDefaults.standard.set(lowLevel, forKey: "batteryLow") }
    }

    @Published private(set) var percent: Int?
    @Published private(set) var onPower = false

    private var watching = false
    private var warnedLow = false
    private var alertNumber = 0

    init() {
        lowLevel = UserDefaults.standard.object(forKey: "batteryLow") as? Double ?? 20
        super.init(id: "battery", name: "Battery", icon: "battery.100",
                   summary: "Level in the corner, alerts when you plug in or run low", tint: .green)
    }

    override var hasPage: Bool { false }
    override var hasOptions: Bool { true }
    override var hasBadge: Bool { percent != nil }

    override func badge() -> AnyView {
        AnyView(BatteryBadge(feature: self))
    }

    override func options() -> AnyView {
        AnyView(BatteryOptions(feature: self))
    }

    override func start() {
        read(announce: false)
        guard !watching else { return }
        watching = true
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let feature = Unmanaged<BatteryFeature>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in feature.read(announce: true) }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, CFRunLoopMode.defaultMode)
        }
    }

    private func read(announce: Bool) {
        guard isRunning,
              let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let full = info[kIOPSMaxCapacityKey] as? Int, full > 0
            else { continue }
            let level = Int((Double(current) / Double(full) * 100).rounded())
            let plugged = (info[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let changed = plugged != onPower
            percent = level
            onPower = plugged
            if plugged || Double(level) > lowLevel { warnedLow = false }
            guard announce else { return }
            if changed {
                alert(icon: plugged ? "bolt.fill" : "battery.75", color: plugged ? Color.green : nil, seconds: 3)
            } else if !plugged && Double(level) <= lowLevel && !warnedLow {
                warnedLow = true
                alert(icon: "battery.25", color: Color.red, seconds: 6)
            }
            return
        }
    }

    private func alert(icon: String, color: Color?, seconds: UInt64) {
        alertNumber += 1
        let mine = alertNumber
        compact = CompactItem(icon: icon, text: "\(percent ?? 0)%", color: color, priority: 80)
        Task {
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if mine == alertNumber { compact = nil }
        }
    }
}

struct BatteryOptions: View {
    @ObservedObject var feature: BatteryFeature

    var body: some View {
        Stepper("Warn me at \(Int(feature.lowLevel))%", value: $feature.lowLevel, in: 5...50, step: 5)
    }
}

struct BatteryBadge: View {
    @ObservedObject var feature: BatteryFeature

    var body: some View {
        HStack(spacing: 4) {
            if feature.onPower {
                Image(systemName: "bolt.fill").accessibilityLabel("Plugged in")
            }
            Text("\(feature.percent ?? 0)%")
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit())
    }
}
