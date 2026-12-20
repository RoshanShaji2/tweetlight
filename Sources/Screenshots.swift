// Spots new screenshots, wherever they are saved. macOS marks each one, so a
// Spotlight search finds them without looking through any folder.

import Foundation

@MainActor
final class ScreenshotWatcher {
    private let query = NSMetadataQuery()
    private var observer: NSObjectProtocol?
    private var startedAt = Date()
    private let found: ([URL]) -> Void

    init(found: @escaping ([URL]) -> Void) {
        self.found = found
    }

    func start() {
        guard observer == nil else { return }
        startedAt = Date()
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture = 1")
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        observer = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidUpdate, object: query, queue: .main
        ) { [weak self] note in
            let added = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? []
            let files: [(path: String, date: Date)] = added.compactMap { item in
                guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
                let date = item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date ?? Date()
                return (path, date)
            }
            Task { @MainActor in self?.receive(files) }
        }
        query.start()
    }

    func stop() {
        query.stop()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    // Older screenshots can turn up too, when a folder is moved or indexed again.
    private func receive(_ files: [(path: String, date: Date)]) {
        let new = files.filter { $0.date >= startedAt && !$0.path.contains("/.") }
        if !new.isEmpty { found(new.map { URL(fileURLWithPath: $0.path) }) }
    }
}
