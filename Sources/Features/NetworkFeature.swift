// Live download and upload speed, with the last minute drawn as a graph.

import SwiftUI

final class NetworkFeature: Feature {
    static let samples = 60

    @Published private(set) var down: Double = 0        // bytes per second
    @Published private(set) var up: Double = 0
    @Published private(set) var downHistory: [Double] = Array(repeating: 0, count: NetworkFeature.samples)
    @Published private(set) var upHistory: [Double] = Array(repeating: 0, count: NetworkFeature.samples)
    @Published var inBits: Bool {
        didSet {
            UserDefaults.standard.set(inBits, forKey: "networkBits")
            showClosed()
        }
    }
    @Published var besideNotch: Bool {
        didSet {
            UserDefaults.standard.set(besideNotch, forKey: "networkClosed")
            restart()
        }
    }

    private var ticker: Timer?
    private var last: (received: UInt64, sent: UInt64, at: Date)?
    private var isVisible = false

    init() {
        inBits = UserDefaults.standard.bool(forKey: "networkBits")
        besideNotch = UserDefaults.standard.bool(forKey: "networkClosed")
        super.init(id: "network", name: "Network Speed", icon: "arrow.up.arrow.down",
                   summary: "Live download and upload speed, and the last minute as a graph",
                   tint: .indigo, onByDefault: false)
    }

    override func start() { restart() }

    override func stop() {
        ticker?.invalidate()
        ticker = nil
        last = nil
    }

    override func islandOpened() {
        isVisible = true
        restart()
    }

    override func islandClosed() {
        isVisible = false
        restart()
    }

    override func page() -> AnyView {
        AnyView(NetworkPage(feature: self))
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(NetworkOptions(feature: self))
    }

    // Measures only while you look at it, or when it is shown beside the notch.
    private func restart() {
        let needed = isRunning && (isVisible || besideNotch)
        if !besideNotch { compact = nil }
        guard needed else {
            ticker?.invalidate()
            ticker = nil
            last = nil
            return
        }
        guard ticker == nil else { return }
        measure()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.measure() }
        }
    }

    private func measure() {
        let bytes = SystemMeter.networkBytes()
        let date = Date()
        // The counters start again from nought now and then, so a step backwards is skipped.
        if let last, bytes.received >= last.received, bytes.sent >= last.sent {
            let seconds = max(date.timeIntervalSince(last.at), 0.1)
            down = Double(bytes.received - last.received) / seconds
            up = Double(bytes.sent - last.sent) / seconds
            downHistory = Array((downHistory + [down]).suffix(NetworkFeature.samples))
            upHistory = Array((upHistory + [up]).suffix(NetworkFeature.samples))
        }
        last = (bytes.received, bytes.sent, date)
        showClosed()
    }

    private func showClosed() {
        guard isRunning, besideNotch else { return }
        let next = CompactItem(icon: "arrow.down", text: speed(down), priority: 3)
        if compact != next { compact = next }
    }

    func speed(_ bytesPerSecond: Double) -> String {
        if inBits {
            let bits = bytesPerSecond * 8
            if bits < 1_000_000 { return String(format: "%.0f kb/s", bits / 1000) }
            return String(format: bits < 100_000_000 ? "%.1f Mb/s" : "%.0f Mb/s", bits / 1_000_000)
        }
        if bytesPerSecond < 1_000_000 { return String(format: "%.0f KB/s", bytesPerSecond / 1000) }
        return String(format: bytesPerSecond < 100_000_000 ? "%.1f MB/s" : "%.0f MB/s", bytesPerSecond / 1_000_000)
    }
}

struct NetworkPage: View {
    @ObservedObject var feature: NetworkFeature
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                reading("Download", feature.down, icon: "arrow.down", color: accent)
                reading("Upload", feature.up, icon: "arrow.up", color: ink.opacity(0.75))
            }
            .frame(width: 150, alignment: .leading)
            SpeedGraph(down: feature.downHistory, up: feature.upHistory, downColor: accent,
                       upColor: ink.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 10)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
    }

    private func reading(_ title: String, _ value: Double, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(feature.speed(value))
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(title).font(.system(size: 11)).opacity(0.6)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// Both speeds over the last minute, on the same scale, newest on the right.
struct SpeedGraph: View {
    var down: [Double]
    var up: [Double]
    var downColor: Color
    var upColor: Color

    var body: some View {
        Canvas { context, size in
            let top = max(down.max() ?? 0, up.max() ?? 0, 50_000)
            func line(_ values: [Double]) -> Path {
                var path = Path()
                guard values.count > 1 else { return path }
                let step = size.width / CGFloat(values.count - 1)
                for (index, value) in values.enumerated() {
                    let point = CGPoint(x: CGFloat(index) * step,
                                        y: size.height - CGFloat(value / top) * (size.height - 2) - 1)
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                return path
            }
            var area = line(down)
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [downColor.opacity(0.35), downColor.opacity(0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line(down), with: .color(downColor), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            context.stroke(line(up), with: .color(upColor),
                           style: StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: [4, 3]))
        }
    }
}

struct NetworkOptions: View {
    @ObservedObject var feature: NetworkFeature

    var body: some View {
        Toggle("Show the download speed beside the notch", isOn: $feature.besideNotch)
        Toggle("Show in bits (Mb/s), like speed tests", isOn: $feature.inBits)
    }
}
