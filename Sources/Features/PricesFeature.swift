// Prices you follow. Crypto comes from CoinGecko and needs no key. US stocks
// come from Finnhub with your own free key. This only shows prices.

import AppKit
import SwiftUI

enum MarketKind: String, Codable {
    case crypto, stock
}

struct MarketItem: Codable, Equatable, Identifiable {
    var kind: MarketKind
    var code: String            // CoinGecko id or stock symbol
    var symbol: String
    var name: String

    var id: String { kind.rawValue + ":" + code }
}

struct Quote: Equatable {
    var price: Double
    var change: Double          // percent, over a day
    var currency: String

    var priceText: String {
        let digits = price >= 1000 ? 0 : (price >= 1 ? 2 : 4)
        return price.formatted(.currency(code: currency).precision(.fractionLength(digits)))
    }

    var changeText: String { String(format: "%.1f%%", abs(change)) }
}

// The parts of the answers this feature reads.
private struct CoinSearch: Decodable {
    struct Coin: Decodable {
        var id: String
        var name: String
        var symbol: String
    }

    var coins: [Coin]
}

private struct StockSearch: Decodable {
    struct Match: Decodable {
        var symbol: String
        var description: String
    }

    var result: [Match]
}

private struct StockQuote: Decodable {
    var c: Double               // current price
    var dp: Double?             // change in percent
}

private enum FetchProblem: Error {
    case offline, busy, refused
}

final class PricesFeature: Feature {
    static let limit = 12
    static let currencies = ["GBP", "USD", "EUR", "INR"]

    @Published private(set) var items: [MarketItem] = [] {
        didSet { store() }
    }
    @Published private(set) var quotes: [String: Quote] = [:]
    @Published private(set) var results: [MarketItem] = []
    @Published private(set) var message = ""
    @Published private(set) var pinned: String      // shown beside the notch, or empty
    @Published var isSearching = false
    @Published var currency: String {
        didSet {
            UserDefaults.standard.set(currency, forKey: "priceCurrency")
            refresh(force: true)
        }
    }
    @Published private(set) var hasKey = false

    private var key = ""
    private var ticker: Timer?
    private var updatedAt = Date.distantPast
    private var isVisible = false
    private var loading = false
    private var waiting = false
    private var searchNumber = 0

    init() {
        let region = Locale.current.currency?.identifier ?? "USD"
        let usual = PricesFeature.currencies.contains(region) ? region : "USD"
        currency = UserDefaults.standard.string(forKey: "priceCurrency") ?? usual
        pinned = UserDefaults.standard.string(forKey: "pricePinned") ?? ""
        super.init(id: "prices", name: "Stocks and Crypto", icon: "chart.line.uptrend.xyaxis",
                   summary: "Prices you follow. Pin one to see it beside the notch", tint: .mint)
        if let saved = UserDefaults.standard.data(forKey: "priceItems"),
           let decoded = try? JSONDecoder().decode([MarketItem].self, from: saved) {
            items = decoded
        }
        if let file = PricesFeature.keyFile, let saved = try? String(contentsOf: file, encoding: .utf8) {
            key = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            hasKey = !key.isEmpty
        }
    }

    var hasStocks: Bool { items.contains(where: { $0.kind == .stock }) }
    var hasCrypto: Bool { items.contains(where: { $0.kind == .crypto }) }

    // MARK: Life

    override func start() {
        refresh(force: false)
        ticker = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: false) }
        }
    }

    override func stop() {
        ticker?.invalidate()
        ticker = nil
    }

    override func islandOpened() {
        isVisible = true
        refresh(force: false)
    }

    override func islandClosed() {
        isVisible = false
        isSearching = false
    }

    override func page() -> AnyView {
        AnyView(PricesPage(feature: self))
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(PricesOptions(feature: self))
    }

    // MARK: The list

    func openSearch() {
        results = []
        message = ""
        isSearching = true
    }

    func add(_ item: MarketItem) {
        isSearching = false
        guard !items.contains(where: { $0.id == item.id }) else { return }
        items = Array((items + [item]).suffix(PricesFeature.limit))
        refresh(force: true)
    }

    func remove(_ item: MarketItem) {
        items.removeAll { $0.id == item.id }
        quotes[item.id] = nil
        if pinned == item.id { pin(nil) }
    }

    func pin(_ item: MarketItem?) {
        pinned = item?.id ?? ""
        UserDefaults.standard.set(pinned, forKey: "pricePinned")
        showPinned()
    }

    private func store() {
        if let encoded = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(encoded, forKey: "priceItems")
        }
    }

    private func showPinned() {
        guard isRunning, let item = items.first(where: { $0.id == pinned }), let quote = quotes[item.id] else {
            compact = nil
            return
        }
        let icon = quote.change < 0 ? "arrow.down.right" : "arrow.up.right"
        let next = CompactItem(icon: icon, text: "\(item.symbol) \(quote.priceText)",
                               color: quote.change < 0 ? .red : .green, priority: 2, bubble: false)
        if compact != next { compact = next }
    }

    // MARK: The key

    // Kept out of the settings, so it is never part of an exported file.
    private static var keyFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MyIsland/finnhub-key")   // the old name, kept so a saved key stays
    }

    func setKey(_ text: String) {
        key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        hasKey = !key.isEmpty
        guard let file = PricesFeature.keyFile else { return }
        if key.isEmpty {
            try? FileManager.default.removeItem(at: file)
        } else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            // Only your user account can read the file.
            _ = FileManager.default.createFile(atPath: file.path, contents: Data(key.utf8),
                                               attributes: [.posixPermissions: 0o600])
        }
        refresh(force: true)
    }

    // MARK: Prices

    // Every minute while you look at it. Every five for a pinned price. Otherwise never.
    private func refresh(force: Bool) {
        guard isRunning, !items.isEmpty else { return }
        let age = Date().timeIntervalSince(updatedAt)
        if force {
            if loading || age < 4 {
                refreshLater()
                return
            }
        } else {
            guard !loading, (isVisible && age >= 58) || (!pinned.isEmpty && age >= 290) else { return }
        }
        loading = true
        updatedAt = Date()
        Task {
            await load()
            loading = false
            showPinned()
        }
    }

    // Adding several prices in a row makes one request, not one each.
    private func refreshLater() {
        guard !waiting else { return }
        waiting = true
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            waiting = false
            refresh(force: true)
        }
    }

    private func load() async {
        var problem = ""
        let coins = items.filter { $0.kind == .crypto }
        if !coins.isEmpty {
            do {
                let code = currency.lowercased()
                let answer: [String: [String: Double?]] = try await fetch(
                    "https://api.coingecko.com/api/v3/simple/price",
                    ["ids": coins.map { $0.code }.joined(separator: ","), "vs_currencies": code,
                     "include_24hr_change": "true"])
                for coin in coins {
                    guard let values = answer[coin.code], let price = values[code] ?? nil else { continue }
                    let change = values[code + "_24h_change"] ?? nil
                    quotes[coin.id] = Quote(price: price, change: change ?? 0, currency: code.uppercased())
                }
            } catch {
                problem = explain(error, source: "CoinGecko")
            }
        }
        for stock in items where stock.kind == .stock && hasKey {
            do {
                let answer: StockQuote = try await fetch("https://finnhub.io/api/v1/quote",
                                                         ["symbol": stock.code], key: key)
                if answer.c > 0 {
                    quotes[stock.id] = Quote(price: answer.c, change: answer.dp ?? 0, currency: "USD")
                }
            } catch {
                problem = explain(error, source: "Finnhub")
                break
            }
        }
        if !isSearching { message = problem }
    }

    // MARK: Finding

    func search(_ text: String, kind: MarketKind) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if kind == .stock && !hasKey {
            results = []
            message = "Stocks need a free Finnhub key. Add it in Settings, Features, Stocks and Crypto, Options."
            return
        }
        searchNumber += 1
        let mine = searchNumber
        results = []
        message = "Searching…"
        Task {
            do {
                let found = try await find(query, kind: kind)
                guard mine == searchNumber else { return }
                results = Array(found.prefix(10))
                message = found.isEmpty ? "Nothing found. Try the symbol, like BTC or AAPL." : ""
            } catch {
                guard mine == searchNumber else { return }
                message = explain(error, source: kind == .crypto ? "CoinGecko" : "Finnhub")
            }
        }
    }

    private func find(_ query: String, kind: MarketKind) async throws -> [MarketItem] {
        switch kind {
        case .crypto:
            let answer: CoinSearch = try await fetch("https://api.coingecko.com/api/v3/search", ["query": query])
            return answer.coins.map {
                MarketItem(kind: .crypto, code: $0.id, symbol: $0.symbol.uppercased(), name: $0.name)
            }
        case .stock:
            let answer: StockSearch = try await fetch("https://finnhub.io/api/v1/search",
                                                      ["q": query, "exchange": "US"], key: key)
            return answer.result.map {
                MarketItem(kind: .stock, code: $0.symbol, symbol: $0.symbol, name: $0.description.capitalized)
            }
        }
    }

    private func fetch<Answer: Decodable>(_ address: String, _ query: [String: String],
                                          key: String = "") async throws -> Answer {
        guard var parts = URLComponents(string: address) else { throw FetchProblem.offline }
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url else { throw FetchProblem.offline }
        var request = URLRequest(url: url, timeoutInterval: 12)
        if !key.isEmpty { request.setValue(key, forHTTPHeaderField: "X-Finnhub-Token") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw FetchProblem.busy }
        if status == 401 || status == 403 { throw FetchProblem.refused }
        return try JSONDecoder().decode(Answer.self, from: data)
    }

    private func explain(_ error: Error, source: String) -> String {
        switch error as? FetchProblem {
        case .busy: return "\(source) is busy. Prices update again in a minute."
        case .refused: return "\(source) refused the request. Check the key in Options."
        default: return "Couldn’t reach \(source). Check your connection."
        }
    }
}

struct PricesPage: View {
    @ObservedObject var feature: PricesFeature
    @State private var text = ""
    @State private var kind = MarketKind.crypto
    @Environment(\.ink) private var ink
    @Environment(\.look) private var look

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8),
                           GridItem(.flexible(), spacing: 8)]

    var body: some View {
        if feature.isSearching {
            search
        } else if feature.items.isEmpty {
            MessagePage(icon: "chart.line.uptrend.xyaxis", title: "Follow a price",
                        detail: "Crypto works straight away. US stocks need a free key.",
                        buttonTitle: "Add") { feature.openSearch() }
        } else {
            list
        }
    }

    // MARK: List

    private var list: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(feature.items) { item in
                            card(item)
                        }
                    }
                }
                RoundButton(icon: "plus", label: "Add a price") { feature.openSearch() }
            }
            HStack(spacing: 6) {
                Text(feature.message.isEmpty ? "Right-click a price to pin or remove it" : feature.message)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if feature.hasCrypto { credit("Data by CoinGecko", "https://www.coingecko.com") }
                if feature.hasStocks { credit("Finnhub", "https://finnhub.io") }
            }
            .font(.system(size: 10))
        }
    }

    private func credit(_ title: String, _ address: String) -> some View {
        Button {
            if let url = URL(string: address) { NSWorkspace.shared.open(url) }
        } label: {
            Text(title).underline()
        }
        .buttonStyle(IslandButtonStyle())
    }

    private func card(_ item: MarketItem) -> some View {
        let quote = feature.quotes[item.id]
        let isPinned = feature.pinned == item.id
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(item.symbol).font(.system(size: 12, weight: .semibold))
                if isPinned { Image(systemName: "pin.fill").font(.system(size: 8)) }
                Spacer(minLength: 0)
                if let quote { change(quote) }
            }
            Text(quote?.priceText ?? (item.kind == .stock && !feature.hasKey ? "Needs key" : "…"))
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: min(look.buttonShape.radius(for: 44), 13), style: .continuous)
            .fill(ink.opacity(isPinned ? 0.2 : 0.1)))
        .contentShape(Rectangle())
        .help(item.name)
        .contextMenu {
            Button(isPinned ? "Unpin" : "Show Beside the Notch") { feature.pin(isPinned ? nil : item) }
            Button("Remove") { feature.remove(item) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.name)
    }

    // An arrow as well as a colour, so it can be read without seeing red and green.
    private func change(_ quote: Quote) -> some View {
        let isDown = quote.change < 0
        return HStack(spacing: 2) {
            Image(systemName: isDown ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill")
                .font(.system(size: 7))
                .foregroundStyle(isDown ? Color.red : Color.green)
            Text(quote.changeText).font(.system(size: 11, weight: .medium).monospacedDigit())
        }
        .accessibilityLabel(isDown ? "Down \(quote.changeText)" : "Up \(quote.changeText)")
    }

    // MARK: Search

    private var search: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PillButton(title: "Crypto", filled: kind == .crypto) { change(to: .crypto) }.frame(width: 72)
                PillButton(title: "Stocks", filled: kind == .stock) { change(to: .stock) }.frame(width: 72)
                IslandField(prompt: kind == .crypto ? "Bitcoin or BTC" : "Apple or AAPL", text: $text) {
                    feature.search(text, kind: kind)
                }
                RoundButton(icon: "xmark", label: "Close search") { feature.isSearching = false }
            }
            if feature.results.isEmpty {
                Text(feature.message.isEmpty ? "Type a name and press Return." : feature.message)
                    .font(.system(size: 13))
                    .opacity(0.8)
                    .lineLimit(3)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(feature.results) { item in
                            result(item)
                        }
                    }
                }
            }
        }
    }

    private func change(to next: MarketKind) {
        kind = next
        if text.isEmpty { feature.openSearch() } else { feature.search(text, kind: next) }
    }

    private func result(_ item: MarketItem) -> some View {
        Button {
            text = ""
            feature.add(item)
        } label: {
            HStack(spacing: 8) {
                Text(item.symbol).font(.system(size: 13, weight: .semibold))
                Text(item.name).font(.system(size: 13)).opacity(0.75)
                Spacer(minLength: 0)
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ink.opacity(0.1)))
        }
        .buttonStyle(IslandButtonStyle())
    }
}

struct PricesOptions: View {
    @ObservedObject var feature: PricesFeature
    @State private var draft = ""

    var body: some View {
        Picker("Crypto prices in", selection: $feature.currency) {
            ForEach(PricesFeature.currencies, id: \.self) { code in
                Text(code).tag(code)
            }
        }
        LabeledContent("Finnhub key", value: feature.hasKey ? "Saved" : "Not set")
        HStack {
            SecureField("Paste your key", text: $draft)
            Button("Save") {
                feature.setKey(draft)
                draft = ""
            }
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        HStack {
            Button("Get a Free Key") {
                if let url = URL(string: "https://finnhub.io/register") { NSWorkspace.shared.open(url) }
            }
            if feature.hasKey {
                Button("Remove Key", role: .destructive) { feature.setKey("") }
            }
        }
        Text("The free plan covers US stocks, for personal use. The key stays in a file on this Mac.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}
