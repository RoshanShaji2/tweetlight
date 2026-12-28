// Internet radio with six presets, like a car radio. Stations come from
// radio-browser.info, a free community list. No account is needed.

import AVFoundation
import SwiftUI

struct Station: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var address: String
    var country: String
}

// The parts of the radio-browser answer this feature reads.
private struct StationAnswer: Decodable {
    var stationuuid: String
    var name: String
    var url_resolved: String
    var countrycode: String?
    var codec: String?
}

enum RadioStatus: Equatable {
    case off, connecting, playing, failed

    var text: String {
        switch self {
        case .off: return "Off"
        case .connecting: return "Tuning…"
        case .playing: return "On air"
        case .failed: return "No signal"
        }
    }
}

final class RadioFeature: Feature {
    static let slots = 6

    @Published private(set) var presets: [Station?] = Array(repeating: nil, count: RadioFeature.slots)
    @Published private(set) var slot = 0
    @Published private(set) var status = RadioStatus.off
    @Published private(set) var results: [Station] = []
    @Published private(set) var message = ""
    @Published var isSearching = false

    private var player: AVPlayer?
    private var ticker: Timer?
    private var startedAt = Date()
    private var searchNumber = 0

    private static let servers = [
        "https://de1.api.radio-browser.info", "https://de2.api.radio-browser.info",
        "https://nl1.api.radio-browser.info", "https://at1.api.radio-browser.info"
    ]

    init() {
        super.init(id: "radio", name: "Radio", icon: "radio.fill",
                   summary: "Internet radio with six presets, like in a car", tint: .orange)
        if let saved = UserDefaults.standard.data(forKey: "radioPresets"),
           let decoded = try? JSONDecoder().decode([Station?].self, from: saved),
           decoded.count == RadioFeature.slots {
            presets = decoded
        }
        slot = min(max(UserDefaults.standard.integer(forKey: "radioSlot"), 0), RadioFeature.slots - 1)
    }

    var station: Station? { presets[slot] }

    override func stop() { turnOff() }

    override func islandClosed() { isSearching = false }

    override func page() -> AnyView {
        AnyView(RadioPage(feature: self))
    }

    // MARK: Playing

    func choose(_ index: Int) {
        select(index)
        if presets[index] == nil {
            turnOff()
            openSearch()
        } else {
            play()
        }
    }

    func toggle() {
        if status == .off || status == .failed { play() } else { turnOff() }
    }

    func play() {
        // Station addresses come from a public list, so only web streams are played.
        guard let station, let url = URL(string: station.address),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        // Don't play over your music.
        for music in Player.allCases where music.isRunning {
            Task { await music.send("pause") }
        }
        player?.pause()
        let next = AVPlayer(url: url)
        player = next
        next.play()
        startedAt = Date()
        status = .connecting
        showCompact()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        Task { await countClick(station) }
    }

    func turnOff() {
        ticker?.invalidate()
        ticker = nil
        player?.pause()
        player = nil
        status = .off
        compact = nil
    }

    private func check() {
        guard let player else { return }
        if player.currentItem?.status == .failed {
            fail()
        } else if player.timeControlStatus == .playing {
            if status != .playing {
                status = .playing
                showCompact()
            }
        } else if Date().timeIntervalSince(startedAt) > 20 && status == .connecting {
            fail()
        }
    }

    private func fail() {
        turnOff()
        status = .failed
    }

    private func showCompact() {
        compact = CompactItem(icon: "radio.fill", animated: true, priority: 12)
    }

    // MARK: Presets

    func openSearch() {
        results = []
        message = ""
        isSearching = true
    }

    // Saves the station on the selected button and plays it.
    func save(_ station: Station) {
        presets[slot] = station
        store()
        isSearching = false
        play()
    }

    func remove(_ index: Int) {
        if index == slot { turnOff() }
        presets[index] = nil
        store()
    }

    private func select(_ index: Int) {
        slot = index
        UserDefaults.standard.set(index, forKey: "radioSlot")
    }

    private func store() {
        if let encoded = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(encoded, forKey: "radioPresets")
        }
    }

    // MARK: Finding stations

    func search(_ text: String) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { find(["name": name]) }
    }

    func findPopular() {
        find(["countrycode": Locale.current.region?.identifier ?? "GB"])
    }

    private func find(_ filter: [String: String]) {
        searchNumber += 1
        let mine = searchNumber
        message = "Searching…"
        results = []
        var query = filter
        query["limit"] = "30"
        query["hidebroken"] = "true"
        query["is_https"] = "true"
        query["order"] = "clickcount"
        query["reverse"] = "true"
        Task {
            let answers: [StationAnswer]? = await fetch("/json/stations/search", query)
            guard mine == searchNumber else { return }
            guard let answers else {
                message = "Couldn’t reach the station list. Check your connection."
                return
            }
            results = Array(answers.compactMap { read($0) }.prefix(12))
            message = results.isEmpty ? "No stations found. Try another name." : ""
        }
    }

    // Only encrypted streams in formats the Mac can play.
    private func read(_ answer: StationAnswer) -> Station? {
        let codec = (answer.codec ?? "").uppercased()
        let name = answer.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard answer.url_resolved.hasPrefix("https://"), !name.isEmpty,
              codec.hasPrefix("MP3") || codec.hasPrefix("AAC") else { return nil }
        return Station(id: answer.stationuuid, name: name, address: answer.url_resolved,
                       country: answer.countrycode ?? "")
    }

    // The station list asks apps to report each play, so it can rank stations.
    private func countClick(_ station: Station) async {
        guard let url = URL(string: RadioFeature.servers[0] + "/json/url/" + station.id) else { return }
        _ = try? await URLSession.shared.data(for: request(url))
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Tweetlight/10.2", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func fetch<Answer: Decodable>(_ path: String, _ query: [String: String]) async -> Answer? {
        for server in RadioFeature.servers {
            guard var parts = URLComponents(string: server + path) else { continue }
            parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            guard let url = parts.url,
                  let data = try? await URLSession.shared.data(for: request(url)).0,
                  let answer = try? JSONDecoder().decode(Answer.self, from: data) else { continue }
            return answer
        }
        return nil
    }
}

struct RadioPage: View {
    @ObservedObject var feature: RadioFeature
    @State private var text = ""
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent
    @Environment(\.onAccent) private var onAccent
    @Environment(\.look) private var look

    var body: some View {
        if feature.isSearching {
            search
        } else {
            tuner
        }
    }

    // MARK: Tuner

    private var tuner: some View {
        VStack(spacing: 10) {
            display
            HStack(spacing: 7) {
                ForEach(0..<RadioFeature.slots, id: \.self) { index in
                    preset(index)
                }
                RoundButton(icon: feature.status == .off || feature.status == .failed ? "play.fill" : "stop.fill",
                            label: feature.status == .off || feature.status == .failed ? "Play" : "Stop") {
                    if feature.station == nil { feature.openSearch() } else { feature.toggle() }
                }
                .padding(.leading, 5)
                RoundButton(icon: "magnifyingglass", label: "Find a station for this button") {
                    feature.openSearch()
                }
            }
        }
    }

    private var display: some View {
        let glow = look.displayTint
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text(feature.station?.name ?? "Empty. Press search to find a station")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Circle()
                    .fill(feature.status == .playing ? Color.red : Color.gray.opacity(0.6))
                    .frame(width: 7, height: 7)
                Text(feature.status.text).font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 14)
            TunerScale(place: (Double(feature.slot) + 0.5) / Double(RadioFeature.slots), color: glow,
                       needle: look.needleColor.color)
                .frame(height: 32)
        }
        .foregroundStyle(glow)
        .padding(.top, 9)
        .padding(.bottom, 5)
        .frame(height: 70)
        .modifier(DisplayGlass(tint: glow))
    }

    private func preset(_ index: Int) -> some View {
        let isSelected = index == feature.slot
        let isEmpty = feature.presets[index] == nil
        return Button {
            feature.choose(index)
        } label: {
            Text("\(index + 1)")
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: look.buttonShape.radius(for: 34), style: .continuous)
                    .fill(isSelected ? accent : ink.opacity(look.buttonFill)))
                .foregroundStyle(isSelected ? onAccent : ink)
                .opacity(isEmpty && !isSelected ? 0.6 : 1)
        }
        .buttonStyle(IslandButtonStyle(lifts: true))
        .help(feature.presets[index]?.name ?? "Empty")
        .accessibilityLabel("Preset \(index + 1), \(feature.presets[index]?.name ?? "empty")")
        .contextMenu {
            if !isEmpty {
                Button("Remove Station") { feature.remove(index) }
            }
        }
    }

    // MARK: Search

    private var search: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IslandField(prompt: "Station for button \(feature.slot + 1)", text: $text) { feature.search(text) }
                PillButton(title: "Popular") { feature.findPopular() }.frame(width: 82)
                RoundButton(icon: "xmark", label: "Close search") { feature.isSearching = false }
            }
            if feature.results.isEmpty {
                Text(feature.message.isEmpty ? "Type a name and press Return, or see what’s popular." : feature.message)
                    .font(.system(size: 13))
                    .opacity(0.75)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(feature.results) { station in
                            result(station)
                        }
                    }
                }
            }
        }
    }

    private func result(_ station: Station) -> some View {
        Button {
            text = ""
            feature.save(station)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill").font(.system(size: 10))
                Text(station.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Text(station.country).font(.system(size: 11)).opacity(0.7)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ink.opacity(0.1)))
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityHint("Saves and plays this station")
    }
}

// The glowing scale of an old radio. The needle moves to the selected preset.
struct TunerScale: View {
    var place: Double           // 0 to 1
    var color: Color
    var needle: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let count = 60
                    let inset: CGFloat = 14
                    let step = (size.width - inset * 2) / CGFloat(count)
                    for index in 0...count {
                        let isLong = index % 10 == 5
                        let tick = CGRect(x: inset + CGFloat(index) * step - 0.6, y: 2,
                                          width: 1.2, height: isLong ? 12 : 6)
                        context.fill(Path(tick), with: .color(color.opacity(isLong ? 0.9 : 0.45)))
                        if isLong {
                            let label = Text("\(index / 10 + 1)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(color.opacity(0.9))
                            context.draw(label, at: CGPoint(x: tick.midX, y: 22))
                        }
                    }
                }
                Capsule().fill(needle)
                    .frame(width: 2.5, height: 16)
                    .shadow(color: needle.opacity(0.8), radius: 4)
                    .offset(x: 14 + (width - 28) * CGFloat(place) - 1.25)
            }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.82), value: place)
        .accessibilityHidden(true)
    }
}
