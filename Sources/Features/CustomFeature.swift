// Features made in Settings, without code: a shell command's output,
// a set of shortcuts, or a note.

import AppKit
import SwiftUI

enum CustomKind: String, Codable, CaseIterable {
    case command, shortcuts, note

    var title: String {
        switch self {
        case .command: return "Command"
        case .shortcuts: return "Buttons"
        case .note: return "Note"
        }
    }

    var summary: String {
        switch self {
        case .command: return "Shows what a command prints"
        case .shortcuts: return "Buttons that open websites, apps or files"
        case .note: return "Your own text"
        }
    }
}

struct CustomItem: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name = "New feature"
    var icon = "star.fill"
    var kind: CustomKind = .command
    var content = ""
    var seconds: Double = 60
    var showWhenClosed = false

    static var templates: [CustomItem] {
        [
            CustomItem(name: "Free storage", icon: "internaldrive", kind: .command,
                       content: "df -H / | awk 'NR==2 {print $4 \" free of \" $2}'", seconds: 300),
            CustomItem(name: "Busiest apps", icon: "cpu", kind: .command,
                       content: "ps -Aceo pcpu,comm -r | head -5", seconds: 10),
            CustomItem(name: "IP address", icon: "wifi", kind: .command,
                       content: "ipconfig getifaddr en0 || echo 'Not connected'", seconds: 60),
            CustomItem(name: "Weather", icon: "cloud.sun.fill", kind: .command,
                       content: "curl -s --max-time 10 'https://wttr.in/London?format=%C+%t'", seconds: 1800),
            CustomItem(name: "My Buttons", icon: "square.grid.2x2.fill", kind: .shortcuts,
                       content: "GitHub | https://github.com\nDownloads | ~/Downloads\nTerminal | Terminal"),
            CustomItem(name: "Note", icon: "note.text", kind: .note, content: "Write something here.")
        ]
    }
}

struct Shortcut: Equatable {
    var name: String
    var target: String

    // One per line: Name | web address, file path, app name or shortcut:Name
    static func parse(_ text: String) -> [Shortcut] {
        text.components(separatedBy: .newlines).compactMap { line in
            let parts = line.split(separator: "|", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard let name = parts.first, !name.isEmpty else { return nil }
            let target = parts.count > 1 ? parts[1] : name
            return target.isEmpty ? nil : Shortcut(name: name, target: target)
        }
    }

    @MainActor
    func open() {
        if target.hasPrefix("shortcut:") {
            let name = String(target.dropFirst("shortcut:".count))
            Task { _ = await runProcess("/usr/bin/shortcuts", ["run", name], timeout: 300) }
        } else if target.contains("://"), let url = URL(string: target) {
            NSWorkspace.shared.open(url)
        } else if target.hasPrefix("/") || target.hasPrefix("~") {
            let path = (target as NSString).expandingTildeInPath
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else {
            let app = target
            Task { _ = await runProcess("/usr/bin/open", ["-a", app], timeout: 20) }
        }
    }
}

final class CustomFeature: Feature {
    let item: CustomItem

    @Published private(set) var output = ""
    @Published private(set) var failed = false

    private var ticker: Timer?
    private var busy = false
    private var lastRun = Date.distantPast

    init(item: CustomItem) {
        self.item = item
        super.init(id: item.id, name: item.name, icon: item.icon,
                   summary: item.kind.summary, tint: .indigo)
    }

    override func start() {
        guard item.kind == .command else { return }
        refresh()
        ticker = Timer.scheduledTimer(withTimeInterval: max(item.seconds, 5), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    override func stop() {
        ticker?.invalidate()
        ticker = nil
    }

    override func islandOpened() {
        if Date().timeIntervalSince(lastRun) >= max(item.seconds, 5) { refresh() }
    }

    override func page() -> AnyView {
        AnyView(CustomPage(feature: self))
    }

    // Nothing runs in the background unless the result is visible.
    private func tick() {
        if item.showWhenClosed || islandIsOpen { refresh() }
    }

    private func refresh() {
        guard item.kind == .command, !item.content.isEmpty, !busy else { return }
        busy = true
        lastRun = Date()
        Task {
            let result = await runShell(item.content)
            busy = false
            guard isRunning else { return }
            failed = !result.succeeded
            output = String(result.output.prefix(2000))
            let firstLine = output.components(separatedBy: .newlines).first ?? ""
            if item.showWhenClosed && result.succeeded && !firstLine.isEmpty {
                compact = CompactItem(icon: item.icon, text: firstLine, priority: 5, bubble: false)
            } else {
                compact = nil
            }
        }
    }
}

struct CustomPage: View {
    @ObservedObject var feature: CustomFeature
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        switch feature.item.kind {
        case .command:
            commandPage
        case .shortcuts:
            shortcutsPage
        case .note:
            scrollingText(feature.item.content)
        }
    }

    private var commandPage: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(feature.failed ? "\(feature.name): the command failed" : feature.name)
                .font(.system(size: 12))
                .opacity(0.7)
            scrollingText(feature.output.isEmpty ? "No output yet" : feature.output)
        }
    }

    private func scrollingText(_ text: String) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            Text(text)
                .font(.system(size: text.contains("\n") ? 13 : 18, weight: .medium).monospacedDigit())
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var shortcutsPage: some View {
        let items = Shortcut.parse(feature.item.content)
        return ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { pair in
                    PillButton(title: pair.element.name) { pair.element.open() }
                }
            }
        }
    }
}
