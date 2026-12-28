// Stops the screen from sleeping, for a while or until you turn it off.

import Foundation
import IOKit.pwr_mgt
import SwiftUI

final class AwakeFeature: Feature {
    @Published private(set) var isOn = false
    @Published private(set) var end: Date?

    private var assertion = IOPMAssertionID(0)
    private var ticker: Timer?

    init() {
        super.init(id: "awake", name: "Keep Awake", icon: "cup.and.saucer.fill",
                   summary: "Stops the screen from sleeping while you need it", tint: .brown, onByDefault: false)
    }

    override func stop() { turnOff() }

    override func page() -> AnyView {
        AnyView(AwakePage(feature: self))
    }

    func turnOn(hours: Double?) {
        turnOff()
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Tweetlight Keep Awake" as CFString, &id)
        guard result == kIOReturnSuccess else { return }
        assertion = id
        isOn = true
        end = hours.map { Date().addingTimeInterval($0 * 3600) }
        compact = CompactItem(icon: icon, until: end, priority: 4)
        if let end {
            let timer = Timer.scheduledTimer(withTimeInterval: max(end.timeIntervalSinceNow, 1),
                                             repeats: false) { [weak self] _ in
                Task { @MainActor in self?.turnOff() }
            }
            ticker = timer
        }
    }

    func turnOff() {
        ticker?.invalidate()
        ticker = nil
        if isOn { _ = IOPMAssertionRelease(assertion) }
        isOn = false
        end = nil
        compact = nil
    }
}

struct AwakePage: View {
    @ObservedObject var feature: AwakeFeature

    var body: some View {
        if feature.isOn {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your Mac is staying awake").font(.system(size: 14, weight: .semibold))
                    if let end = feature.end {
                        HStack(spacing: 4) {
                            Text("Ends in")
                            CountdownText(end: end)
                        }
                        .font(.system(size: 12).monospacedDigit())
                        .opacity(0.75)
                    } else {
                        Text("Until you turn it off").font(.system(size: 12)).opacity(0.75)
                    }
                }
                Spacer()
                CircleButton(icon: "xmark", label: "Turn off", tint: nil) { feature.turnOff() }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Keep the screen on for").font(.system(size: 14, weight: .semibold))
                HStack(spacing: 10) {
                    PillButton(title: "30 min") { feature.turnOn(hours: 0.5) }
                    PillButton(title: "1 hour") { feature.turnOn(hours: 1) }
                    PillButton(title: "3 hours") { feature.turnOn(hours: 3) }
                    PillButton(title: "Until off") { feature.turnOn(hours: nil) }
                }
            }
        }
    }
}
