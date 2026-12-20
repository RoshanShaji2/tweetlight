// Drop files on the notch to park them, then drag them out or AirDrop them.
// Files stay where they are. The shelf only remembers the location.

import AppKit
import QuickLookThumbnailing
import SwiftUI

final class ShelfFeature: Feature {
    @Published private(set) var files: [URL] = []
    @Published var keepsScreenshots: Bool {
        didSet {
            UserDefaults.standard.set(keepsScreenshots, forKey: "shelfScreenshots")
            watchScreenshots()
        }
    }

    private static let key = "shelf"
    private var watcher: ScreenshotWatcher?

    init() {
        keepsScreenshots = UserDefaults.standard.object(forKey: "shelfScreenshots") as? Bool ?? true
        super.init(id: "shelf", name: "File Shelf", icon: "tray.full.fill",
                   summary: "Drop files on the notch, drag them out later or AirDrop them. Catches new screenshots", tint: .blue)
        let paths = UserDefaults.standard.stringArray(forKey: ShelfFeature.key) ?? []
        files = paths.map { URL(fileURLWithPath: $0) }
    }

    override func start() {
        update(files)
        watchScreenshots()
    }

    override func stop() {
        watcher?.stop()
        watcher = nil
    }

    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(ShelfOptions(feature: self))
    }

    private func watchScreenshots() {
        guard isRunning, keepsScreenshots else {
            watcher?.stop()
            watcher = nil
            return
        }
        guard watcher == nil else { return }
        let next = ScreenshotWatcher { [weak self] files in self?.addScreenshots(files) }
        watcher = next
        next.start()
    }

    private func addScreenshots(_ new: [URL]) {
        receive(files: new)
        let title = new.count == 1 ? "Screenshot saved" : "\(new.count) screenshots saved"
        showPeek(Peek(title: title, subtitle: "On the shelf"))
    }

    override func islandOpened() { update(files) }
    override var acceptsFiles: Bool { true }
    override var scrollsSideways: Bool { true }

    override func receive(files new: [URL]) {
        // Newest first.
        let added = new.filter { url in !files.contains(where: { $0.path == url.path }) }
        update(Array((added + files).prefix(30)))
    }

    override func page() -> AnyView {
        AnyView(ShelfPage(feature: self))
    }

    func remove(_ url: URL) { update(files.filter { $0 != url }) }

    func clear() { update([]) }

    func airDrop() {
        guard let service = NSSharingService(named: .sendViaAirDrop), !files.isEmpty else { return }
        NSApplication.shared.activate(ignoringOtherApps: true)
        service.perform(withItems: files)
    }

    private func update(_ list: [URL]) {
        let existing = list.filter { FileManager.default.fileExists(atPath: $0.path) }
        if existing != files { files = existing }
        UserDefaults.standard.set(existing.map { $0.path }, forKey: ShelfFeature.key)
        let item = existing.isEmpty ? nil
            : CompactItem(icon: icon, text: "\(existing.count)", priority: 3, bubble: false)
        if compact != item { compact = item }
    }
}

struct ShelfOptions: View {
    @ObservedObject var feature: ShelfFeature

    var body: some View {
        Toggle("Put new screenshots on the shelf", isOn: $feature.keepsScreenshots)
        Text("The picture stays where macOS saved it. The shelf only points to it.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

// A small picture of the file, or its icon until that is ready.
struct FileThumbnail: View {
    var url: URL
    @State private var image: NSImage?

    var body: some View {
        Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .frame(width: 60, height: 48)
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 60, height: 48),
                                                           scale: 2, representationTypes: .thumbnail)
                let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                image = result?.nsImage
            }
    }
}

struct ShelfPage: View {
    @ObservedObject var feature: ShelfFeature
    @Environment(\.ink) private var ink

    var body: some View {
        if feature.files.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 22))
                Text("Drop files here").font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(ink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
        } else {
            HStack(spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(feature.files, id: \.self) { url in
                            tile(url)
                        }
                    }
                }
                VStack(spacing: 8) {
                    PillButton(title: "AirDrop") { feature.airDrop() }
                    PillButton(title: "Clear") { feature.clear() }
                }
                .frame(width: 88)
            }
        }
    }

    private func tile(_ url: URL) -> some View {
        VStack(spacing: 4) {
            FileThumbnail(url: url)
            Text(url.lastPathComponent)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: 76)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Remove from Shelf") { feature.remove(url) }
        }
    }
}
