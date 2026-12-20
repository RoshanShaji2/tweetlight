// Battery of AirPods and other Bluetooth devices. The levels come from the
// Mac's own System Information tool, so only devices that report one show up.

import Foundation
import SwiftUI

struct DeviceBattery: Equatable, Identifiable {
    var name: String
    var kind: String
    var left: Int?              // percent
    var right: Int?
    var box: Int?               // the charging case
    var main: Int?

    var id: String { name }

    var icon: String {
        if name.localizedCaseInsensitiveContains("airpods") { return "airpods" }
        switch kind.lowercased() {
        case "headphones", "headset": return "headphones"
        case "mouse": return "computermouse.fill"
        case "keyboard": return "keyboard.fill"
        default: return "dot.radiowaves.left.and.right"
        }
    }

    var levels: [(title: String, value: Int)] {
        var result: [(title: String, value: Int)] = []
        if let main { result.append(("Battery", main)) }
        if let left { result.append(("Left", left)) }
        if let right { result.append(("Right", right)) }
        if let box { result.append(("Case", box)) }
        return result
    }

    // The lowest level that matters while using it. The case does not.
    var lowest: Int? { [main, left, right].compactMap { $0 }.min() }

    var summary: String {
        if let main { return "\(main)%" }
        var parts: [String] = []
        if let left { parts.append("L \(left)%") }
        if let right { parts.append("R \(right)%") }
        return parts.joined(separator: "  ")
    }

    // Reads the report of: system_profiler SPBluetoothDataType -json
    static func parse(_ data: Data) -> [DeviceBattery] {
        guard let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = report["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var found: [DeviceBattery] = []
        for section in sections {
            let connected = section["device_connected"] as? [[String: Any]] ?? []
            for entry in connected {
                for (name, value) in entry {
                    guard let details = value as? [String: Any] else { continue }
                    let device = DeviceBattery(
                        name: name,
                        kind: details["device_minorType"] as? String ?? "",
                        left: percent(details["device_batteryLevelLeft"]),
                        right: percent(details["device_batteryLevelRight"]),
                        box: percent(details["device_batteryLevelCase"]),
                        main: percent(details["device_batteryLevelMain"]))
                    if !device.levels.isEmpty { found.append(device) }
                }
            }
        }
        return found.sorted { $0.name < $1.name }
    }

    private static func percent(_ value: Any?) -> Int? {
        guard let text = value as? String else { return nil }
        return Int(text.filter { $0.isNumber })
    }
}

final class DevicesFeature: Feature {
    static let lowLevel = 20    // percent

    @Published private(set) var devices: [DeviceBattery] = []

    private var ticker: Timer?
    private var watching = false
    private var reading = false
    private var warned: Set<String> = []
    private var lastRead = Date.distantPast

    init() {
        super.init(id: "devices", name: "Headphone Battery", icon: "airpods",
                   summary: "AirPods and Bluetooth battery when they connect, and a warning when low", tint: .green)
    }

    override var hasPage: Bool { !devices.isEmpty }

    override func page() -> AnyView {
        AnyView(DevicesPage(feature: self))
    }

    override func start() {
        refresh(announce: false)
        ticker = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkAgain() }
        }
        guard !watching else { return }
        watching = true
        AudioOutput.watchCurrent { [weak self] in
            Task { @MainActor in self?.outputChanged() }
        }
    }

    override func stop() {
        ticker?.invalidate()
        ticker = nil
        devices = []
    }

    override func islandOpened() {
        if Date().timeIntervalSince(lastRead) > 60 { refresh(announce: false) }
    }

    // Nothing to check while no device with a battery is connected.
    private func checkAgain() {
        if !devices.isEmpty { refresh(announce: false) }
    }

    // Headphones need a moment before they report their battery.
    private func outputChanged() {
        guard isRunning else { return }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            refresh(announce: true)
        }
    }

    private func refresh(announce: Bool) {
        guard isRunning, !reading else { return }
        reading = true
        lastRead = Date()
        Task {
            let result = await runProcess("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 20)
            reading = false
            guard isRunning, result.succeeded else { return }
            let found = DeviceBattery.parse(Data(result.output.utf8))
            if found != devices { devices = found }
            warned = warned.filter { name in found.contains(where: { $0.name == name }) }

            let output = AudioOutput.currentName()
            if announce, let device = found.first(where: { $0.name == output }) {
                showPeek(Peek(title: device.name, subtitle: device.summary), seconds: 4)
            } else if let low = found.first(where: { isLow($0) && !warned.contains($0.name) }) {
                warned.insert(low.name)
                showPeek(Peek(title: "\(low.name) battery is low", subtitle: low.summary), seconds: 5)
            }
        }
    }

    private func isLow(_ device: DeviceBattery) -> Bool {
        (device.lowest ?? 100) <= DevicesFeature.lowLevel
    }
}

struct DevicesPage: View {
    @ObservedObject var feature: DevicesFeature

    var body: some View {
        if feature.devices.isEmpty {
            MessagePage(icon: "airpods", title: "No battery to show",
                        detail: "Connect AirPods or another device that reports its battery.")
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 34) {
                    ForEach(feature.devices) { device in
                        HStack(spacing: 16) {
                            VStack(spacing: 6) {
                                Image(systemName: device.icon).font(.system(size: 30))
                                Text(device.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                            }
                            .frame(width: 96)
                            ForEach(Array(device.levels.enumerated()), id: \.offset) { pair in
                                GaugeRing(title: pair.element.title, value: Double(pair.element.value) / 100)
                            }
                        }
                    }
                }
            }
        }
    }
}
