// Now playing and controls for Spotify and Apple Music.

import AppKit
import SwiftUI

struct Track: Equatable, Sendable {
    var player: Player
    var isPlaying: Bool
    var title: String
    var artist: String
    var duration: Double
    var position: Double
    var readAt: Date
    var artworkURL: String
    var id: String

    func elapsed(at date: Date) -> Double {
        let moved = isPlaying ? date.timeIntervalSince(readAt) : 0
        return min(max(position + moved, 0), max(duration, 0))
    }
}

enum Player: String, CaseIterable, Sendable {
    case spotify
    case music

    var bundleID: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .music: return "com.apple.Music"
        }
    }

    var appName: String {
        switch self {
        case .spotify: return "Spotify"
        case .music: return "Music"
        }
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private var readScript: String {
        let art = self == .spotify ? "artwork url of theTrack" : "\"\""
        let ident = self == .spotify ? "id of theTrack" : "persistent ID of theTrack"
        return """
        set fieldSep to character id 31
        tell application "\(appName)"
            set isOn to "0"
            if player state is playing then set isOn to "1"
            set theTrack to current track
            set theTitle to name of theTrack
            set theArtist to artist of theTrack
            set theLength to duration of theTrack
            set thePlace to player position
            set theArt to \(art)
            set theID to \(ident)
        end tell
        set partOne to isOn & fieldSep & theTitle & fieldSep & theArtist & fieldSep & (theLength as text)
        return partOne & fieldSep & (thePlace as text) & fieldSep & theArt & fieldSep & theID
        """
    }

    func read() async -> (track: Track?, denied: Bool) {
        let result = await runAppleScript(readScript)
        guard result.succeeded else { return (nil, result.errors.contains("-1743")) }
        let parts = result.output.components(separatedBy: "\u{1F}")
        guard parts.count == 7, !parts[1].isEmpty else { return (nil, false) }
        let rawDuration = parseNumber(parts[3])
        let track = Track(
            player: self,
            isPlaying: parts[0] == "1",
            title: parts[1],
            artist: parts[2],
            duration: self == .spotify ? rawDuration / 1000 : rawDuration,
            position: parseNumber(parts[4]),
            readAt: Date(),
            artworkURL: parts[5],
            id: parts[6]
        )
        return (track, false)
    }

    func send(_ command: String) async {
        _ = await runAppleScript("tell application \"\(appName)\" to \(command)")
    }

    func artworkData(for track: Track) async -> Data? {
        switch self {
        case .spotify:
            let address = track.artworkURL.replacingOccurrences(of: "http://", with: "https://")
            guard address.hasPrefix("https://"), let url = URL(string: address) else { return nil }
            return try? await URLSession.shared.data(from: url).0
        case .music:
            let path = NSTemporaryDirectory() + "myisland-artwork"
            let script = """
            tell application "Music" to set artData to raw data of artwork 1 of current track
            set artFile to open for access POSIX file "\(path)" with write permission
            set eof artFile to 0
            write artData to artFile
            close access artFile
            return "ok"
            """
            guard await runAppleScript(script).succeeded else { return nil }
            return try? Data(contentsOf: URL(fileURLWithPath: path))
        }
    }
}

func parseNumber(_ text: String) -> Double {
    // AppleScript writes decimals with a comma in some regions.
    Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
}

final class MusicFeature: Feature {
    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accessDenied = false

    private var watching = false
    private var fetching = false
    private var fetchAgain = false
    private var artworkID = ""
    private var artworkColor: Color? {
        didSet { if glow != artworkColor { glow = artworkColor } }
    }
    private var lastSong = ""

    init() {
        super.init(id: "music", name: "Music", icon: "music.note",
                   summary: "What’s playing in Spotify or Apple Music, with controls", tint: .pink)
    }

    override func page() -> AnyView {
        AnyView(MusicPage(feature: self))
    }

    override func islandOpened() { refresh() }

    override func start() {
        refresh()
        guard !watching else { return }
        watching = true
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
    }

    func refresh() {
        guard isRunning else { return }
        guard !fetching else {
            fetchAgain = true
            return
        }
        fetching = true
        Task {
            var found: [Track] = []
            var denied = false
            for player in Player.allCases where player.isRunning {
                let result = await player.read()
                if let item = result.track { found.append(item) }
                if result.denied { denied = true }
            }
            let previous = track?.player
            let best = found.first(where: { $0.isPlaying })
                ?? found.first(where: { $0.player == previous })
                ?? found.first
            accessDenied = denied && best == nil
            track = best
            announceNewSong()
            updateCompact()
            fetching = false
            await loadArtwork()
            updateCompact()
            if fetchAgain {
                fetchAgain = false
                refresh()
            }
        }
    }

    func control(_ command: String) {
        guard let player = track?.player, player.isRunning else { return }
        Task {
            await player.send(command)
            try? await Task.sleep(nanoseconds: 250_000_000)
            refresh()
        }
    }

    func seek(to fraction: Double) {
        guard var current = track, current.duration > 0 else { return }
        current.position = min(max(fraction, 0), 1) * current.duration
        current.readAt = Date()
        track = current
        control("set player position to " + String(format: "%.1f", current.position))
    }

    // Drops the song title down for a moment when a new song starts.
    private func announceNewSong() {
        guard isRunning, let track, track.isPlaying, track.id != lastSong else { return }
        let isFirst = lastSong.isEmpty
        lastSong = track.id
        if !isFirst && !islandIsOpen {
            showPeek(Peek(title: track.title, subtitle: track.artist))
        }
    }

    private func updateCompact() {
        if isRunning, let track, track.isPlaying {
            let item = CompactItem(icon: icon, image: artwork, color: artworkColor, animated: true, priority: 10)
            if compact != item { compact = item }
        } else if compact != nil {
            compact = nil
        }
    }

    private func loadArtwork() async {
        guard let track else {
            artwork = nil
            artworkColor = nil
            artworkID = ""
            return
        }
        guard track.id != artworkID else { return }
        artworkID = track.id
        artwork = nil
        artworkColor = nil
        let data = await track.player.artworkData(for: track)
        guard artworkID == track.id, let data else { return }
        artwork = NSImage(data: data)
        artworkColor = artwork.flatMap { mainColor(of: $0) }
    }
}

// The average colour of the cover, made bright enough to show on black.
func mainColor(of image: NSImage) -> Color? {
    guard let cover = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    var pixel = [UInt8](repeating: 0, count: 4)
    let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                      bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.interpolationQuality = .medium
        context.draw(cover, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return true
    }
    guard drawn else { return nil }
    let average = NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                          blue: CGFloat(pixel[2]) / 255, alpha: 1)
    return Color(hue: Double(average.hueComponent),
                 saturation: min(Double(average.saturationComponent) * 1.2, 0.75),
                 brightness: max(Double(average.brightnessComponent), 0.9))
}

struct MusicPage: View {
    @ObservedObject var feature: MusicFeature
    @Environment(\.look) private var look
    @Environment(\.isPreview) private var isPreview
    @State private var sample = Track(player: .music, isPlaying: true, title: "Song title", artist: "Artist",
                                      duration: 214, position: 62, readAt: Date(), artworkURL: "", id: "sample")

    var body: some View {
        if let track = feature.track ?? (isPreview ? sample : nil) {
            switch look.player {
            case .modern:
                player(track)
            case .cassette:
                PicturePlayer(feature: feature, track: track) { CassettePicture(track: track) }
            case .vinyl:
                PicturePlayer(feature: feature, track: track) {
                    RecordPicture(track: track, image: feature.artwork)
                }
            case .stereo:
                StereoPlayer(feature: feature, track: track)
            }
        } else if feature.accessDenied {
            MessagePage(icon: "lock.fill", title: "Music access is off",
                        detail: "Turn on Tweetlight under Automation.", buttonTitle: "Open Settings") {
                let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
                if let url = URL(string: address) { NSWorkspace.shared.open(url) }
            }
        } else {
            MessagePage(icon: "music.note", title: "Nothing playing",
                        detail: "Play a song in Spotify or Music.")
        }
    }

    private func player(_ track: Track) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 13) {
                Artwork(image: feature.artwork, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 15, weight: .semibold))
                    Text(track.artist).font(.system(size: 13)).opacity(0.65)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                WaveBars(album: feature.glow, height: 22, moves: track.isPlaying)
            }
            ProgressLine(track: track) { feature.seek(to: $0) }
            TransportButtons(isPlaying: track.isPlaying, spacing: 24) { feature.control($0) }
        }
    }
}

// Click or drag to move through the song.
struct ProgressLine: View {
    var track: Track
    var seek: (Double) -> Void
    @State private var dragged: Double?
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent
    @Environment(\.look) private var look

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            line(elapsed: dragged.map { $0 * track.duration } ?? track.elapsed(at: context.date))
        }
        .frame(height: 14)
    }

    private func line(elapsed: Double) -> some View {
        let fraction: Double = track.duration > 0 ? elapsed / track.duration : 0
        return HStack(spacing: 10) {
            Text(clockText(elapsed.rounded(.down))).opacity(0.65)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.25))
                    Capsule().fill(look.tintProgress ? accent : ink)
                        .frame(width: proxy.size.width * CGFloat(fraction))
                }
                .frame(height: dragged == nil ? 6 : 9)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: dragged == nil)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragged = min(max(Double(value.location.x / max(proxy.size.width, 1)), 0), 1)
                        }
                        .onEnded { _ in
                            if let target = dragged { seek(target) }
                            dragged = nil
                        }
                )
            }
            .frame(height: 14)
            Text("-" + clockText((track.duration - elapsed).rounded(.down))).opacity(0.65)
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
    }
}
