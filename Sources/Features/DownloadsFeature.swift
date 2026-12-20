// Progress of files arriving in the Downloads folder. Browsers report it to
// macOS, the same way Finder gets its progress bars. The tab only shows while
// something is downloading.

import AppKit
import SwiftUI

struct DownloadItem: Equatable, Identifiable {
    var id: UUID
    var name: String
    var fraction: Double        // 0 to 1
    var speed: Int?             // bytes per second
    var timeLeft: Double?       // seconds
}

final class DownloadsFeature: Feature {
    @Published private(set) var items: [DownloadItem] = []

    private var live: [(id: UUID, progress: Progress)] = []
    private var subscriber: Any?
    private var ticker: Timer?

    static var folder: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    init() {
        super.init(id: "downloads", name: "Downloads", icon: "arrow.down.circle.fill",
                   summary: "A progress ring beside the notch while files download", tint: .blue)
    }

    override var hasPage: Bool { !items.isEmpty }

    override func page() -> AnyView {
        AnyView(DownloadsPage(feature: self))
    }

    override func start() {
        guard subscriber == nil, let folder = DownloadsFeature.folder else { return }
        subscriber = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
            let id = UUID()
            Task { @MainActor in self?.began(id, progress) }
            return { [weak self] in
                Task { @MainActor in self?.ended(id) }
            }
        }
    }

    override func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        live = []
        update()
    }

    private func began(_ id: UUID, _ progress: Progress) {
        // Copying or unzipping into the folder is reported too, but is not a download.
        if let kind = progress.fileOperationKind, kind != .downloading { return }
        live.append((id, progress))
        update()
    }

    private func ended(_ id: UUID) {
        guard let index = live.firstIndex(where: { $0.id == id }) else { return }
        let progress = live[index].progress
        let shown = items.first(where: { $0.id == id })
        let isDone = progress.isFinished || (shown?.fraction ?? 0) > 0.98
        live.remove(at: index)
        update()
        if isDone && !progress.isCancelled {
            showPeek(Peek(title: shown?.name ?? "Download", subtitle: "Downloaded"), seconds: 4)
        }
    }

    private func update() {
        let next = live.map { entry in
            DownloadItem(id: entry.id, name: name(of: entry.progress),
                         fraction: min(max(entry.progress.fractionCompleted, 0), 1),
                         speed: entry.progress.throughput, timeLeft: entry.progress.estimatedTimeRemaining)
        }
        if next != items { items = next }

        if next.isEmpty {
            ticker?.invalidate()
            ticker = nil
            compact = nil
            return
        }
        let average = next.map { $0.fraction }.reduce(0, +) / Double(next.count)
        let item = CompactItem(icon: icon, text: "\(Int(average * 100))%", fraction: average, priority: 40)
        if compact != item { compact = item }
        if ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.update() }
            }
        }
    }

    // Browsers use a temporary name until the file is complete.
    private func name(of progress: Progress) -> String {
        guard let url = progress.fileURL else { return "Download" }
        let isTemporary = ["crdownload", "download", "part"].contains(url.pathExtension.lowercased())
        let name = isTemporary ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        return name.isEmpty || name.hasPrefix("Unconfirmed") ? "Download" : name
    }
}

struct DownloadsPage: View {
    @ObservedObject var feature: DownloadsFeature
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink

    var body: some View {
        if feature.items.isEmpty {
            MessagePage(icon: "arrow.down.circle", title: "No downloads",
                        detail: "This tab appears while a file downloads.")
        } else {
            HStack(spacing: 16) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        ForEach(feature.items) { item in
                            row(item)
                        }
                    }
                }
                PillButton(title: "Open Folder") {
                    if let folder = DownloadsFeature.folder { NSWorkspace.shared.open(folder) }
                }
                .frame(width: 104)
            }
        }
    }

    private func row(_ item: DownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text("\(Int(item.fraction * 100))%")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.2))
                    Capsule().fill(accent).frame(width: proxy.size.width * CGFloat(item.fraction))
                }
            }
            .frame(height: 6)
            Text(detail(item)).font(.system(size: 11).monospacedDigit()).opacity(0.7)
        }
    }

    private func detail(_ item: DownloadItem) -> String {
        var parts: [String] = []
        if let speed = item.speed, speed > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/s")
        }
        if let left = item.timeLeft, left > 0, left < 360_000 { parts.append(clockText(left) + " left") }
        return parts.isEmpty ? "Downloading" : parts.joined(separator: ", ")
    }
}
