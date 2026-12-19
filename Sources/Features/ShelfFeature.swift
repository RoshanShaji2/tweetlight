// Drop files on the notch to park them, then drag them out or AirDrop them.
// Files stay where they are. The shelf only remembers the location.

import AppKit
import SwiftUI

final class ShelfFeature: Feature {
    @Published private(set) var files: [URL] = []
    private static let key = "shelf"

    init() {
        super.init(id: "shelf", name: "File Shelf", icon: "tray.full.fill",
                   summary: "Drop files on the notch, drag them out later or AirDrop them", tint: .blue)
        let paths = UserDefaults.standard.stringArray(forKey: ShelfFeature.key) ?? []
        files = paths.map { URL(fileURLWithPath: $0) }
    }

    override func start() { update(files) }
    override func islandOpened() { update(files) }
    override var acceptsFiles: Bool { true }
    override var scrollsSideways: Bool { true }

    override func receive(files new: [URL]) {
        var next = files
        for url in new where !next.contains(where: { $0.path == url.path }) { next.append(url) }
        update(Array(next.suffix(30)))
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
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 48, height: 48)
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
