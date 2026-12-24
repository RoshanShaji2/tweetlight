// Weather from open-meteo.com. Free, no account. Only the city is sent.

import SwiftUI

struct Place: Codable, Equatable {
    var name: String
    var latitude: Double
    var longitude: Double
}

struct Forecast: Equatable {
    struct Day: Equatable {
        var label: String
        var code: Int
        var high: Double
        var low: Double
    }

    var temperature: Double
    var code: Int
    var isDay: Bool
    var days: [Day]
}

// The parts of the open-meteo answers this feature reads.
private struct PlaceAnswer: Decodable {
    var results: [Place]?
}

private struct ForecastAnswer: Decodable {
    struct Current: Decodable {
        var temperature_2m: Double
        var weather_code: Int
        var is_day: Int
    }

    struct Daily: Decodable {
        var time: [String]
        var weather_code: [Int]
        var temperature_2m_max: [Double]
        var temperature_2m_min: [Double]
    }

    var current: Current
    var daily: Daily
}

final class WeatherFeature: Feature {
    @Published private(set) var place: Place?
    @Published private(set) var forecast: Forecast?
    @Published private(set) var message = ""
    @Published var fahrenheit: Bool {
        didSet {
            UserDefaults.standard.set(fahrenheit, forKey: "weatherFahrenheit")
            refresh(force: true)
        }
    }

    private var updatedAt = Date.distantPast
    private var requestNumber = 0

    init() {
        fahrenheit = UserDefaults.standard.bool(forKey: "weatherFahrenheit")
        super.init(id: "weather", name: "Weather", icon: "cloud.sun.fill",
                   summary: "Now and the next three days for your city", tint: .blue, onByDefault: false)
        if let saved = UserDefaults.standard.data(forKey: "weatherPlace") {
            place = try? JSONDecoder().decode(Place.self, from: saved)
        }
    }

    override func start() { refresh(force: false) }
    override func islandOpened() { refresh(force: false) }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(WeatherPage(feature: self))
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(WeatherOptions(feature: self))
    }

    func search(_ city: String) {
        let name = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        message = "Looking for \(name)…"
        Task {
            let answer: PlaceAnswer? = await fetch("https://geocoding-api.open-meteo.com/v1/search", [
                "name": name, "count": "1", "language": "en", "format": "json"
            ])
            guard let answer else {
                message = "Couldn’t reach the weather service. Check your connection."
                return
            }
            guard let found = answer.results?.first else {
                message = "No city called \(name). Check the spelling."
                return
            }
            message = ""
            place = found
            forecast = nil
            if let encoded = try? JSONEncoder().encode(found) {
                UserDefaults.standard.set(encoded, forKey: "weatherPlace")
            }
            refresh(force: true)
        }
    }

    private func refresh(force: Bool) {
        guard isRunning, let place else { return }
        guard force || Date().timeIntervalSince(updatedAt) > 30 * 60 else { return }
        updatedAt = Date()
        requestNumber += 1
        let mine = requestNumber
        let unit = fahrenheit ? "fahrenheit" : "celsius"
        Task {
            let answer: ForecastAnswer? = await fetch("https://api.open-meteo.com/v1/forecast", [
                "latitude": "\(place.latitude)", "longitude": "\(place.longitude)",
                "current": "temperature_2m,weather_code,is_day",
                "daily": "weather_code,temperature_2m_max,temperature_2m_min",
                "timezone": "auto", "forecast_days": "4", "temperature_unit": unit
            ])
            guard mine == requestNumber else { return }
            guard let answer else {
                updatedAt = .distantPast
                if forecast == nil { message = "Couldn’t load the weather. It tries again next time you open this." }
                return
            }
            message = ""
            forecast = read(answer)
        }
    }

    private func read(_ answer: ForecastAnswer) -> Forecast {
        let daily = answer.daily
        let count = min(daily.time.count, daily.weather_code.count,
                        daily.temperature_2m_max.count, daily.temperature_2m_min.count)
        var days: [Forecast.Day] = []
        for index in 0..<count {
            days.append(Forecast.Day(label: weekday(daily.time[index]), code: daily.weather_code[index],
                                     high: daily.temperature_2m_max[index], low: daily.temperature_2m_min[index]))
        }
        return Forecast(temperature: answer.current.temperature_2m, code: answer.current.weather_code,
                        isDay: answer.current.is_day == 1, days: days)
    }

    private func weekday(_ text: String) -> String {
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.dateFormat = "yyyy-MM-dd"
        guard let date = reader.date(from: text) else { return text }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }

    private func fetch<Answer: Decodable>(_ address: String, _ query: [String: String]) async -> Answer? {
        guard var parts = URLComponents(string: address) else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url,
              let data = try? await URLSession.shared.data(from: url).0 else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: data)
    }
}

// Weather codes as open-meteo lists them.
func weatherLook(_ code: Int, isDay: Bool = true) -> (icon: String, text: String) {
    switch code {
    case 0: return (isDay ? "sun.max.fill" : "moon.stars.fill", "Clear")
    case 1, 2: return (isDay ? "cloud.sun.fill" : "cloud.moon.fill", "Partly cloudy")
    case 3: return ("cloud.fill", "Cloudy")
    case 45, 48: return ("cloud.fog.fill", "Fog")
    case 51...57: return ("cloud.drizzle.fill", "Drizzle")
    case 61...67: return ("cloud.rain.fill", "Rain")
    case 71...77, 85, 86: return ("cloud.snow.fill", "Snow")
    case 80...82: return ("cloud.heavyrain.fill", "Showers")
    case 95...99: return ("cloud.bolt.rain.fill", "Thunderstorm")
    default: return ("cloud.fill", "Cloudy")
    }
}

struct WeatherPage: View {
    @ObservedObject var feature: WeatherFeature
    @State private var city = ""

    var body: some View {
        if let place = feature.place {
            if let forecast = feature.forecast {
                report(place, forecast)
            } else {
                Text(feature.message.isEmpty ? "Loading the weather…" : feature.message)
                    .font(.system(size: 13))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Which city?").font(.system(size: 14, weight: .semibold))
                IslandField(prompt: "Type a city, then press Return", text: $city) { feature.search(city) }
                if !feature.message.isEmpty {
                    Text(feature.message).font(.system(size: 12)).opacity(0.8)
                }
            }
        }
    }

    private func report(_ place: Place, _ forecast: Forecast) -> some View {
        let now = weatherLook(forecast.code, isDay: forecast.isDay)
        return HStack(spacing: 14) {
            Image(systemName: now.icon)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 38))
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(degrees(forecast.temperature))
                    .font(.system(size: 32, weight: .semibold).monospacedDigit())
                Text("\(now.text), \(place.name)")
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .opacity(0.8)
            }
            Spacer(minLength: 0)
            ForEach(Array(forecast.days.dropFirst().prefix(3).enumerated()), id: \.offset) { pair in
                day(pair.element)
            }
        }
    }

    private func day(_ day: Forecast.Day) -> some View {
        VStack(spacing: 6) {
            Text(day.label).font(.system(size: 11)).opacity(0.8)
            Image(systemName: weatherLook(day.code).icon)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 18))
                .frame(height: 22)
            Text(degrees(day.high)).font(.system(size: 12, weight: .semibold).monospacedDigit())
            Text(degrees(day.low)).font(.system(size: 11).monospacedDigit()).opacity(0.7)
        }
        .frame(width: 44)
    }

    private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
}

struct WeatherOptions: View {
    @ObservedObject var feature: WeatherFeature
    @State private var city = ""

    var body: some View {
        LabeledContent("City", value: feature.place?.name ?? "Not set")
        HStack {
            TextField("New city", text: $city)
                .onSubmit { feature.search(city) }
            Button("Find") { feature.search(city) }
        }
        if !feature.message.isEmpty {
            Text(feature.message).foregroundStyle(.secondary)
        }
        Picker("Temperature", selection: $feature.fahrenheit) {
            Text("Celsius").tag(false)
            Text("Fahrenheit").tag(true)
        }
    }
}
