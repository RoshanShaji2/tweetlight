// The time in other cities, beside your own.

import SwiftUI

struct WorldCity: Codable, Hashable, Identifiable {
    var name: String
    var zone: String
    var id: String { name + "|" + zone }
}

final class ClocksFeature: Feature {
    static let limit = 3

    private static let places: [(String, String)] = [
        ("Honolulu", "Pacific/Honolulu"), ("Anchorage", "America/Anchorage"),
        ("Los Angeles", "America/Los_Angeles"), ("Vancouver", "America/Vancouver"),
        ("Denver", "America/Denver"), ("Mexico City", "America/Mexico_City"),
        ("Chicago", "America/Chicago"), ("Toronto", "America/Toronto"),
        ("New York", "America/New_York"), ("São Paulo", "America/Sao_Paulo"),
        ("Buenos Aires", "America/Argentina/Buenos_Aires"), ("Reykjavík", "Atlantic/Reykjavik"),
        ("London", "Europe/London"), ("Dublin", "Europe/Dublin"), ("Lisbon", "Europe/Lisbon"),
        ("Paris", "Europe/Paris"), ("Berlin", "Europe/Berlin"), ("Madrid", "Europe/Madrid"),
        ("Rome", "Europe/Rome"), ("Amsterdam", "Europe/Amsterdam"), ("Stockholm", "Europe/Stockholm"),
        ("Lagos", "Africa/Lagos"), ("Cairo", "Africa/Cairo"), ("Johannesburg", "Africa/Johannesburg"),
        ("Nairobi", "Africa/Nairobi"), ("Athens", "Europe/Athens"), ("Istanbul", "Europe/Istanbul"),
        ("Moscow", "Europe/Moscow"), ("Riyadh", "Asia/Riyadh"), ("Doha", "Asia/Qatar"),
        ("Dubai", "Asia/Dubai"), ("Karachi", "Asia/Karachi"), ("Mumbai", "Asia/Kolkata"),
        ("Delhi", "Asia/Kolkata"), ("Kathmandu", "Asia/Kathmandu"), ("Dhaka", "Asia/Dhaka"),
        ("Bangkok", "Asia/Bangkok"), ("Jakarta", "Asia/Jakarta"), ("Singapore", "Asia/Singapore"),
        ("Kuala Lumpur", "Asia/Kuala_Lumpur"), ("Hong Kong", "Asia/Hong_Kong"),
        ("Shanghai", "Asia/Shanghai"), ("Manila", "Asia/Manila"), ("Seoul", "Asia/Seoul"),
        ("Tokyo", "Asia/Tokyo"), ("Perth", "Australia/Perth"), ("Brisbane", "Australia/Brisbane"),
        ("Sydney", "Australia/Sydney"), ("Melbourne", "Australia/Melbourne"),
        ("Auckland", "Pacific/Auckland")
    ]

    static let choices: [WorldCity] = places
        .map { WorldCity(name: $0.0, zone: $0.1) }
        .filter { TimeZone(identifier: $0.zone) != nil }
        .sorted { $0.name < $1.name }

    @Published var cities: [WorldCity] {
        didSet {
            if let encoded = try? JSONEncoder().encode(cities) {
                UserDefaults.standard.set(encoded, forKey: "worldCities")
            }
        }
    }
    @Published private(set) var now = Date()

    private var ticker: Timer?

    init() {
        if let saved = UserDefaults.standard.data(forKey: "worldCities"),
           let decoded = try? JSONDecoder().decode([WorldCity].self, from: saved) {
            cities = decoded
        } else {
            let usual = ["America/New_York", "Asia/Dubai", "Asia/Tokyo"]
            cities = usual.compactMap { zone in ClocksFeature.choices.first { $0.zone == zone } }
        }
        super.init(id: "clocks", name: "World Clocks", icon: "globe",
                   summary: "The time in up to three other cities", tint: .teal, onByDefault: false)
    }

    override func islandOpened() {
        now = Date()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
    }

    override func islandClosed() {
        ticker?.invalidate()
        ticker = nil
    }

    override func stop() { islandClosed() }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(ClocksPage(feature: self))
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(ClocksOptions(feature: self))
    }

    func add(_ city: WorldCity) {
        guard cities.count < ClocksFeature.limit, !cities.contains(city) else { return }
        cities.append(city)
    }

    func remove(_ city: WorldCity) {
        cities.removeAll { $0 == city }
    }
}

struct ClocksPage: View {
    @ObservedObject var feature: ClocksFeature

    var body: some View {
        HStack(spacing: 10) {
            ClockCard(name: "Here", zone: .current, now: feature.now, isHere: true)
            ForEach(feature.cities) { city in
                ClockCard(name: city.name, zone: TimeZone(identifier: city.zone) ?? .current,
                          now: feature.now, isHere: false)
            }
            if feature.cities.isEmpty {
                Text("Add cities in Settings > Features > World Clocks > Options.")
                    .font(.system(size: 12))
                    .opacity(0.7)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct ClockCard: View {
    var name: String
    var zone: TimeZone
    var now: Date
    var isHere: Bool
    @Environment(\.accent) private var accent

    private var hour: Int {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return calendar.component(.hour, from: now)
    }

    private var time: String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return now.formatted(style)
    }

    // How far ahead or behind, and whether it is already another day there.
    private var difference: String {
        if isHere { return "Your time" }
        let seconds = zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)
        var calendar = Calendar.current
        let localDay = calendar.component(.day, from: now)
        calendar.timeZone = zone
        let theirDay = calendar.component(.day, from: now)
        let day = theirDay == localDay ? "Today" : seconds > 0 ? "Tomorrow" : "Yesterday"
        guard seconds != 0 else { return "Same time" }
        let hours = abs(seconds) / 3600
        let minutes = abs(seconds) % 3600 / 60
        let amount = minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) m"
        return "\(day), \(seconds > 0 ? "+" : "−")\(amount)"
    }

    var body: some View {
        let isDay = (6..<18).contains(hour)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: isDay ? "sun.max.fill" : "moon.stars.fill")
                    .foregroundStyle(isDay ? Color.yellow : accent)
                Text(name).fontWeight(.semibold).lineLimit(1)
            }
            .font(.system(size: 12))
            Text(time)
                .font(.system(size: 26, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(difference)
                .font(.system(size: 11))
                .opacity(0.65)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(isHere ? accent.opacity(0.16) : Color.white.opacity(0.07)))
        .accessibilityElement(children: .combine)
    }
}

struct ClocksOptions: View {
    @ObservedObject var feature: ClocksFeature

    var body: some View {
        ForEach(feature.cities) { city in
            HStack {
                Text(city.name)
                Spacer()
                Button(role: .destructive) {
                    feature.remove(city)
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Remove \(city.name)")
            }
        }
        if feature.cities.count < ClocksFeature.limit {
            Menu("Add a City") {
                ForEach(ClocksFeature.choices.filter { !feature.cities.contains($0) }) { city in
                    Button(city.name) { feature.add(city) }
                }
            }
        } else {
            Text("Remove a city to add another.").foregroundStyle(.secondary)
        }
    }
}
