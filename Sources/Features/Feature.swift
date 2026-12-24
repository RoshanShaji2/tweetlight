// The base class for every feature. To make your own, copy CounterFeature.swift.

import AppKit
import Combine
import SwiftUI

// What a feature shows beside the notch while the island is closed.
struct CompactItem: Equatable {
    var icon = "circle.fill"        // SF Symbol, left side
    var image: NSImage? = nil       // used instead of the icon
    var text = ""                   // right side
    var from: Date? = nil           // with until: shows a progress ring instead of the icon
    var until: Date? = nil          // counts down to this time instead of showing text
    var level: Double? = nil        // 0 to 1, shows a bar instead of text
    var fraction: Double? = nil     // 0 to 1, shows a filling ring instead of the icon
    var color: Color? = nil         // nil uses the accent colour
    var animated = false            // moving waveform on the right
    var priority = 10               // the highest one is shown
    var bubble = true               // may sit in the small second bubble

    // Space needed on each side of the notch.
    var wing: CGFloat {
        if animated { return 42 }
        if level != nil { return 76 }
        var sample = text
        if let until { sample = clockText(until.timeIntervalSinceNow) }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let width = (sample as NSString).size(withAttributes: [.font: font]).width
        return min(max(width.rounded(.up) + 30, 42), 136)
    }
}

// A short message that drops down from the closed island.
struct Peek: Equatable {
    var title: String
    var subtitle = ""
}

@MainActor
class Feature: ObservableObject {
    let id: String
    let name: String
    let icon: String
    let summary: String         // one line, shown in Settings
    let tint: Color             // icon colour in Settings
    let onByDefault: Bool

    // Set this to show something while the island is closed. nil shows nothing.
    @Published var compact: CompactItem?
    @Published private(set) var peek: Peek?

    // Coloured light behind the open page.
    @Published var glow: Color?

    private var peekNumber = 0
    private(set) var isRunning = false
    private(set) var islandIsOpen = false

    init(id: String, name: String, icon: String, summary: String = "",
         tint: Color = .gray, onByDefault: Bool = true) {
        self.id = id
        self.name = name
        self.icon = icon
        self.summary = summary
        self.tint = tint
        self.onByDefault = onByDefault
    }

    // Override what you need.
    func start() {}                                     // switched on, or app launched
    func stop() {}                                      // switched off
    func islandOpened() {}                              // this tab came on screen: refresh here
    func islandClosed() {}                              // this tab left the screen: stop timers here
    var hasPage: Bool { true }                          // false: no tab in the island
    var usesNotch: Bool { true }                        // false: never shows anything while closed
    func page() -> AnyView { AnyView(EmptyView()) }     // the open view, about 100 pt tall
    var hasBadge: Bool { false }                        // true: shows badge() at the top right
    func badge() -> AnyView { AnyView(EmptyView()) }
    var hasOptions: Bool { false }                      // true: options() gets a button in Settings
    func options() -> AnyView { AnyView(EmptyView()) }
    var scrollsSideways: Bool { false }                 // true: swiping scrolls the page, not the tabs
    func scrolled(up amount: Double, onLeft: Bool) {}   // vertical scrolling over the open tab
    var acceptsFiles: Bool { false }                    // true: files can be dropped on the island
    func receive(files: [URL]) {}

    final func showPeek(_ newPeek: Peek, seconds: Double = 3) {
        peekNumber += 1
        let mine = peekNumber
        peek = newPeek
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if mine == peekNumber { peek = nil }
        }
    }

    // Called by FeatureHub.
    final func setRunning(_ on: Bool) {
        guard on != isRunning else { return }
        isRunning = on
        if on {
            start()
        } else {
            stop()
            compact = nil
            peek = nil
        }
    }

    final func setIslandOpen(_ open: Bool) {
        islandIsOpen = open
        guard isRunning else { return }
        if open { islandOpened() } else { islandClosed() }
    }
}

// Keeps the list of features in step with the settings.
@MainActor
final class FeatureHub: ObservableObject {
    @Published private(set) var ordered: [Feature] = []

    private let store: SettingsStore
    private let builtIn: [Feature]
    private var custom: [String: CustomFeature] = [:]
    private var disabled: Set<String> = []
    private var watchers: [AnyCancellable] = []
    private var storeWatcher: AnyCancellable?
    private var islandIsOpen = false
    private weak var visible: Feature?

    // The tab on show in the Settings preview. It updates like a real one.
    weak var previewFeature: Feature? {
        didSet { updateVisible() }
    }

    init(store: SettingsStore) {
        self.store = store
        self.builtIn = allFeatures()
        registerNewFeatures()
        apply(store.data)
        storeWatcher = store.$data.dropFirst().sink { [weak self] data in
            self?.apply(data)
        }
    }

    var active: [Feature] {
        ordered.filter { !disabled.contains($0.id) }
    }

    var pages: [Feature] {
        active.filter { $0.hasPage && !hiddenTabs.contains($0.id) }
    }

    // Where each feature shows, as chosen in Settings.
    private var hiddenTabs: Set<String> = []
    private var quiet: Set<String> = []
    private var rank: [String: Int] = [:]

    private func notchPriority(_ feature: Feature, _ item: CompactItem) -> Int {
        item.priority + (rank[feature.id] ?? 0) * 1000
    }

    var currentPage: Feature? {
        let all = pages
        return all.first(where: { $0.id == store.data.selectedPage }) ?? all.first
    }

    // Everything that wants to show while closed, most important first.
    // A sample for the Show on Notch test in Settings.
    @Published private var sample: CompactItem?
    private var sampleNumber = 0

    func showSample() {
        sampleNumber += 1
        let mine = sampleNumber
        let now = Date()
        sample = CompactItem(icon: "timer", from: now, until: now.addingTimeInterval(8), priority: 10_000)
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if mine == sampleNumber { sample = nil }
        }
    }

    private var compactItems: [CompactItem] {
        (sample.map { [$0] } ?? []) + active.filter { !quiet.contains($0.id) }
            .compactMap { feature -> CompactItem? in
                guard var item = feature.compact else { return nil }
                item.priority = notchPriority(feature, item)
                return item
            }
            .sorted { $0.priority > $1.priority }
    }

    var compactItem: CompactItem? { compactItems.first }

    // The next one goes in a small bubble beside the island.
    var bubbleItem: CompactItem? {
        guard store.data.secondBubble else { return nil }
        return compactItems.dropFirst().first(where: { $0.bubble })
    }

    var peek: Peek? {
        guard store.data.songPeek else { return nil }
        return active.filter { !quiet.contains($0.id) }.compactMap { $0.peek }.first
    }

    var filesFeature: Feature? {
        active.first(where: { $0.acceptsFiles })
    }

    var airDrop: AirDropFeature? {
        active.lazy.compactMap { $0 as? AirDropFeature }.first
    }

    // Moves to the next (1) or previous (-1) tab. Returns false at the ends.
    @discardableResult
    func movePage(by step: Int) -> Bool {
        let all = pages
        guard let current = currentPage,
              let index = all.firstIndex(where: { $0 === current }),
              all.indices.contains(index + step) else { return false }
        store.data.selectedPage = all[index + step].id
        return true
    }

    // Selects the tab of whatever is showing beside the notch.
    func selectActivePage() {
        var best: (feature: Feature, priority: Int)?
        for feature in pages where !quiet.contains(feature.id) {
            guard let item = feature.compact, item.bubble else { continue }
            let priority = notchPriority(feature, item)
            if let top = best, top.priority >= priority { continue }
            best = (feature, priority)
        }
        if let best { store.data.selectedPage = best.feature.id }
    }

    // MARK: Arranging

    // The neighbour a feature would swap with, in the Settings list or among the tabs.
    private func neighbour(of feature: Feature, by step: Int, amongTabs: Bool) -> Feature? {
        let list = amongTabs ? pages : ordered
        guard let index = list.firstIndex(where: { $0 === feature }),
              list.indices.contains(index + step) else { return nil }
        return list[index + step]
    }

    func canMove(_ feature: Feature, by step: Int, amongTabs: Bool) -> Bool {
        neighbour(of: feature, by: step, amongTabs: amongTabs) != nil
    }

    func move(_ feature: Feature, by step: Int, amongTabs: Bool) {
        guard let other = neighbour(of: feature, by: step, amongTabs: amongTabs) else { return }
        var ids = ordered.map { $0.id }
        guard let first = ids.firstIndex(of: feature.id), let second = ids.firstIndex(of: other.id) else { return }
        ids.swapAt(first, second)
        store.data.order = ids
    }

    func showsTab(_ feature: Feature) -> Bool { !store.data.hiddenTabs.contains(feature.id) }

    func setTab(_ feature: Feature, shown: Bool) {
        var list = store.data.hiddenTabs.filter { $0 != feature.id }
        if !shown { list.append(feature.id) }
        store.data.hiddenTabs = list
    }

    func showsOnNotch(_ feature: Feature) -> Bool { !store.data.quiet.contains(feature.id) }

    func setOnNotch(_ feature: Feature, shown: Bool) {
        var list = store.data.quiet.filter { $0 != feature.id }
        if !shown { list.append(feature.id) }
        store.data.quiet = list
    }

    func notchRank(_ feature: Feature) -> Int { store.data.notchRank[feature.id] ?? 0 }

    func setNotchRank(_ feature: Feature, _ value: Int) {
        store.data.notchRank[feature.id] = value == 0 ? nil : value
    }

    // Features seen for the first time start on or off, as they ask.
    private func registerNewFeatures() {
        var data = store.data
        for feature in builtIn where !data.known.contains(feature.id) {
            data.known.append(feature.id)
            if !feature.onByDefault && !data.disabled.contains(feature.id) {
                data.disabled.append(feature.id)
            }
        }
        store.defaultsOff = builtIn.filter { !$0.onByDefault }.map { $0.id }
        if data != store.data { store.data = data }
    }

    // Only the tab you are looking at does any work, so the island opens fast.
    func setIslandOpen(_ open: Bool) {
        islandIsOpen = open
        updateVisible()
    }

    func updateVisible() {
        let next = islandIsOpen ? currentPage : previewFeature
        guard next !== visible else { return }
        let previous = visible
        visible = next
        previous?.setIslandOpen(false)
        next?.setIslandOpen(true)
    }

    private func apply(_ data: SettingsData) {
        let tabs = Set(data.hiddenTabs), still = Set(data.quiet)
        if tabs != hiddenTabs || still != quiet || data.notchRank != rank {
            objectWillChange.send()
            hiddenTabs = tabs
            quiet = still
            rank = data.notchRank
            updateVisible()
        }
        var nextCustom: [String: CustomFeature] = [:]
        var all = builtIn
        for item in data.custom {
            let feature: CustomFeature
            if let old = custom[item.id], old.item == item {
                feature = old
            } else {
                feature = CustomFeature(item: item)
            }
            nextCustom[item.id] = feature
            all.append(feature)
        }
        for (id, old) in custom where nextCustom[id] !== old {
            old.setRunning(false)
        }
        custom = nextCustom

        var rank: [String: Int] = [:]
        for (index, id) in data.order.enumerated() { rank[id] = index }
        let sorted = all.enumerated().sorted { first, second in
            let a = rank[first.element.id] ?? 1000 + first.offset
            let b = rank[second.element.id] ?? 1000 + second.offset
            return a < b
        }.map { $0.element }

        let off = Set(data.disabled)
        let same = sorted.count == ordered.count && zip(sorted, ordered).allSatisfy { $0 === $1 }
        if same && off == disabled { return }
        disabled = off
        ordered = sorted

        watchers = sorted.map { feature in
            feature.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        }
        for feature in sorted { feature.setRunning(!off.contains(feature.id)) }
    }
}
