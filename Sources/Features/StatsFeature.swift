// Processor, memory, storage and network. Only measures while you look at it.

import Darwin
import Foundation
import SwiftUI

struct SystemReading: Equatable {
    var cpu: Double = 0             // 0 to 1
    var memory: Double = 0
    var storage: Double = 0
    var storageFree: Int64 = 0      // bytes
    var down: Double = 0            // bytes per second
    var up: Double = 0
}

// Remembers the last counters, because usage is the change between two readings.
struct SystemMeter {
    private var ticks: (busy: UInt64, all: UInt64)?
    private var traffic: (received: UInt64, sent: UInt64, at: Date)?

    mutating func read() -> SystemReading {
        var result = SystemReading()

        if let now = cpuTicks() {
            if let last = ticks, now.all > last.all, now.busy >= last.busy {
                result.cpu = Double(now.busy - last.busy) / Double(now.all - last.all)
            }
            ticks = now
        }
        result.memory = memoryUsed()

        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
           let total = values.volumeTotalCapacity, total > 0,
           let free = values.volumeAvailableCapacity {
            result.storage = 1 - Double(free) / Double(total)
            result.storageFree = Int64(free)
        }

        let bytes = Self.networkBytes()
        let date = Date()
        if let last = traffic, bytes.received >= last.received, bytes.sent >= last.sent {
            let seconds = max(date.timeIntervalSince(last.at), 0.1)
            result.down = Double(bytes.received - last.received) / seconds
            result.up = Double(bytes.sent - last.sent) / seconds
        }
        traffic = (bytes.received, bytes.sent, date)
        return result
    }

    private func cpuTicks() -> (busy: UInt64, all: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, raw, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        let busy = user + system + nice
        return (busy, busy + idle)
    }

    private func memoryUsed() -> Double {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, raw, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        let pages = UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        let used = Double(pages) * Double(getpagesize())
        return min(used / Double(ProcessInfo.processInfo.physicalMemory), 1)
    }

    // Bytes through Wi-Fi and Ethernet since the Mac started. Network Speed uses this too.
    static func networkBytes() -> (received: UInt64, sent: UInt64) {
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return (0, 0) }
        defer { freeifaddrs(first) }
        var next = first
        while let current = next {
            let entry = current.pointee
            next = entry.ifa_next
            guard let address = entry.ifa_addr, Int32(address.pointee.sa_family) == AF_LINK,
                  String(cString: entry.ifa_name).hasPrefix("en"),
                  let raw = entry.ifa_data else { continue }
            let counters = raw.assumingMemoryBound(to: if_data.self).pointee
            received += UInt64(counters.ifi_ibytes)
            sent += UInt64(counters.ifi_obytes)
        }
        return (received, sent)
    }
}

final class StatsFeature: Feature {
    @Published private(set) var reading = SystemReading()

    private var meter = SystemMeter()
    private var ticker: Timer?

    init() {
        super.init(id: "stats", name: "System Stats", icon: "gauge.with.needle",
                   summary: "Processor, memory, storage and network speed", tint: .cyan, onByDefault: false)
    }

    override func start() { update() }

    override func stop() { islandClosed() }

    override func islandOpened() {
        update()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    override func islandClosed() {
        ticker?.invalidate()
        ticker = nil
    }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(StatsPage(feature: self))
    }

    private func update() { reading = meter.read() }
}

struct StatsPage: View {
    @ObservedObject var feature: StatsFeature

    var body: some View {
        let now = feature.reading
        HStack(spacing: 18) {
            GaugeRing(title: "Processor", value: now.cpu)
            GaugeRing(title: "Memory", value: now.memory)
            GaugeRing(title: "Storage", value: now.storage)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                Label(speed(now.down), systemImage: "arrow.down")
                Label(speed(now.up), systemImage: "arrow.up")
                Label(size(Double(now.storageFree)) + " free", systemImage: "internaldrive")
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .lineLimit(1)
            .frame(width: 124, alignment: .leading)
        }
    }

    private func size(_ bytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func speed(_ bytes: Double) -> String {
        bytes < 1000 ? "0 KB/s" : size(bytes) + "/s"
    }
}

struct GaugeRing: View {
    var title: String
    var value: Double       // 0 to 1
    @Environment(\.accent) private var accent

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(accent.opacity(0.28), lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(min(max(value, 0), 1)))
                    .stroke(accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .frame(width: 60, height: 60)
            Text(title).font(.system(size: 11)).opacity(0.75)
        }
        .accessibilityElement(children: .combine)
    }
}
