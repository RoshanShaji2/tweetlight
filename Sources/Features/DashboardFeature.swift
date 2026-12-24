// A car dashboard that shows what the Mac is doing. The rev meter is the
// processor, the speedometer is the download speed, fuel is the battery.

import Foundation
import IOKit.ps
import SwiftUI

final class DashboardFeature: Feature {
    @Published private(set) var reading = SystemReading()
    @Published private(set) var fuel: Double?       // 0 to 1, nil without a battery

    private var meter = SystemMeter()
    private var ticker: Timer?

    init() {
        super.init(id: "dashboard", name: "Car Dashboard", icon: "car.fill",
                   summary: "Rev meter for the processor, speedometer for downloads, fuel for the battery",
                   tint: .red)
    }

    override func start() { update() }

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
        AnyView(DashboardPage(feature: self))
    }

    private func update() {
        reading = meter.read()
        fuel = readFuel()
    }

    private func readFuel() -> Double? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let full = info[kIOPSMaxCapacityKey] as? Int, full > 0
            else { continue }
            return Double(current) / Double(full)
        }
        return nil
    }
}

struct DashboardPage: View {
    @ObservedObject var feature: DashboardFeature
    @State private var starting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let now = feature.reading
        let megabits = now.down * 8 / 1_000_000
        let revs = String(format: "%.1f", now.cpu * 8)
        let speed = megabits < 10 ? String(format: "%.1f", megabits) : "\(Int(megabits))"
        let charge = feature.fuel ?? 0
        let chargeText = feature.fuel == nil ? "None" : percent(charge)
        HStack(spacing: 0) {
            DialGauge(value: starting ? 1 : now.cpu, marks: ["0", "1", "2", "3", "4", "5", "6", "7", "8"],
                      redFrom: 0.8, readout: revs, unit: "rpm x1000", name: "Processor")
            Spacer(minLength: 8)
            VStack(spacing: 14) {
                LevelGauge(icon: "fuelpump.fill", name: "Battery", value: starting ? 1 : charge,
                           lowIsBad: true, text: chargeText)
                LevelGauge(icon: "thermometer.medium", name: "Memory", value: starting ? 1 : now.memory,
                           lowIsBad: false, text: percent(now.memory))
            }
            .frame(width: 148)
            Spacer(minLength: 8)
            DialGauge(value: starting ? 1 : place(of: megabits), marks: ["0", "1", "10", "100", "1k"],
                      redFrom: 2, readout: speed, unit: "Mb/s", name: "Download")
        }
        .onAppear { sweep() }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    // Needles swing up and back, like switching the ignition on.
    private func sweep() {
        guard !reduceMotion else { return }
        starting = true
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            starting = false
        }
    }

    // Each step on this dial is ten times the one before.
    private func place(of megabits: Double) -> Double {
        if megabits <= 0 { return 0 }
        if megabits <= 1 { return megabits * 0.25 }
        return min(0.25 + log10(megabits) * 0.25, 1)
    }
}

struct DialGauge: View {
    var value: Double           // 0 to 1
    var marks: [String]
    var redFrom: Double         // share of the dial where the red zone starts
    var readout: String
    var unit: String
    var name: String

    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent

    private let size: CGFloat = 116
    private let sweep = 240.0
    @Environment(\.look) private var look
    private var red: Color { look.needleColor.color }

    private var position: Double { min(max(value, 0), 1) }

    var body: some View {
        ZStack {
            Circle().fill(ink.opacity(0.07))
            Circle().trim(from: 0, to: CGFloat(position * sweep / 360))
                .stroke(accent.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(150))
                .padding(2)
            ticks
            labels
            VStack(spacing: 0) {
                Text(readout).font(.system(size: 15, weight: .semibold).monospacedDigit())
                Text(unit).font(.system(size: 8, weight: .medium)).opacity(0.75)
            }
            .offset(y: 36)
            Capsule().fill(red)
                .frame(width: 3, height: 42)
                .offset(y: -17)
                .rotationEffect(.degrees(position * sweep - sweep / 2))
            Circle().fill(Color(white: 0.2))
                .overlay(Circle().strokeBorder(Color(white: 0.45), lineWidth: 1))
                .frame(width: 13, height: 13)
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.55, dampingFraction: 0.78), value: position)
        .help(name)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue("\(readout) \(unit)")
    }

    private var ticks: some View {
        let steps = (marks.count - 1) * 4
        return ZStack {
            ForEach(0...steps, id: \.self) { index in
                let place = Double(index) / Double(steps)
                let isLong = index % 4 == 0
                Capsule()
                    .fill(place >= redFrom ? red : ink.opacity(isLong ? 0.9 : 0.4))
                    .frame(width: isLong ? 2 : 1, height: isLong ? 7 : 4)
                    .offset(y: -size / 2 + (isLong ? 10 : 8.5))
                    .rotationEffect(.degrees(place * sweep - sweep / 2))
            }
        }
    }

    private var labels: some View {
        ZStack {
            ForEach(Array(marks.enumerated()), id: \.offset) { pair in
                let place = Double(pair.offset) / Double(marks.count - 1)
                let angle = (place * sweep - sweep / 2) * Double.pi / 180
                Text(pair.element)
                    .font(.system(size: 9, weight: .semibold))
                    .offset(x: CGFloat(sin(angle)) * 37, y: -CGFloat(cos(angle)) * 37)
            }
        }
    }
}

struct LevelGauge: View {
    var icon: String
    var name: String
    var value: Double           // 0 to 1
    var lowIsBad: Bool
    var text: String

    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent
    @Environment(\.look) private var look

    private var isBad: Bool { lowIsBad ? value < 0.2 : value > 0.9 }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12)).frame(width: 14)
                Text(name).font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                Text(text).font(.system(size: 12, weight: .semibold).monospacedDigit())
            }
            HStack(spacing: 3) {
                ForEach(0..<12, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(color(index))
                        .frame(height: 9)
                }
            }
        }
        .animation(.easeOut(duration: 0.4), value: value)
        .accessibilityElement(children: .combine)
    }

    private func color(_ index: Int) -> Color {
        guard Double(index) < (value * 12).rounded() else { return ink.opacity(0.16) }
        return isBad ? look.needleColor.color : accent
    }
}
