// Everything the user can change, and where it is saved.

import AppKit
import Combine
import ImageIO
import SwiftUI

struct RGB: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ color: Color) {
        let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let value = NSColor(color).usingColorSpace(.sRGB) ?? black
        red = Double(value.redComponent)
        green = Double(value.greenComponent)
        blue = Double(value.blueComponent)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

    // Brightness as the eye sees it, 0 (black) to 1 (white).
    var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

enum BackgroundKind: String, Codable, CaseIterable {
    case black, color, gradient, photo, glass

    var title: String {
        switch self {
        case .black: return "Black"
        case .color: return "Colour"
        case .gradient: return "Gradient"
        case .photo: return "Photo"
        case .glass: return "Glass"
        }
    }
}

enum PhotoSpot: String, Codable, CaseIterable {
    case top, middle, bottom

    var alignment: Alignment {
        switch self {
        case .top: return .top
        case .middle: return .center
        case .bottom: return .bottom
        }
    }
}

enum TextTone: String, Codable, CaseIterable {
    case auto, white, black
}

enum FontChoice: String, Codable, CaseIterable {
    case standard, rounded, serif, mono

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .mono: return "Mono"
        }
    }

    var design: Font.Design {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }
}

enum OpenMode: String, Codable, CaseIterable {
    case hover, click
}

enum DisplayChoice: String, Codable, CaseIterable {
    case notch, main
}

// Reads a value if it is there and valid, and otherwise keeps the default.
// This way a new setting never wipes the saved ones.
extension KeyedDecodingContainer {
    func fill<T: Decodable>(_ value: inout T, _ key: Key) {
        if let found = try? decodeIfPresent(T.self, forKey: key) { value = found }
    }
}

// How the island looks. A theme is a saved Look with a name.
struct Look: Codable, Equatable {
    var background: BackgroundKind = .black
    var color1 = RGB(0.10, 0.16, 0.38)
    var color2 = RGB(0.45, 0.16, 0.46)
    var angle: Double = 0
    var animated = false
    var photoFile = ""
    var photoSpot: PhotoSpot = .middle
    var photoBlur: Double = 0
    var photoDarken: Double = 0.4
    var textTone: TextTone = .auto
    var accent = RGB(1.0, 0.62, 0.04)
    var font: FontChoice = .standard
    var outline: Double = 0
    var corner: Double = 38
    var glow = true                     // album colour behind the music page
    var trim: Trim = .none              // stripes, carbon and other details
    var player: PlayerStyle = .modern   // how the Music page looks
}

extension Look {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        box.fill(&background, .background)
        box.fill(&color1, .color1)
        box.fill(&color2, .color2)
        box.fill(&angle, .angle)
        box.fill(&animated, .animated)
        box.fill(&photoFile, .photoFile)
        box.fill(&photoSpot, .photoSpot)
        box.fill(&photoBlur, .photoBlur)
        box.fill(&photoDarken, .photoDarken)
        box.fill(&textTone, .textTone)
        box.fill(&accent, .accent)
        box.fill(&font, .font)
        box.fill(&outline, .outline)
        box.fill(&corner, .corner)
        box.fill(&glow, .glow)
        box.fill(&trim, .trim)
        box.fill(&player, .player)
    }

    // Same look? The photo only matters when it is the background.
    func matches(_ other: Look) -> Bool {
        var a = self
        var b = other
        if a.background != .photo && b.background != .photo {
            a.photoFile = ""
            b.photoFile = ""
        }
        return a == b
    }
}

struct SettingsData: Codable, Equatable {
    var look = Look()
    var themes: [Theme] = []            // the user's own themes
    var useWhenClosed = false
    var openWidth: Double = 520

    var openMode: OpenMode = .hover
    var openDelay: Double = 0.12        // seconds
    var openOnActive = false
    var swipeTabs = true
    var display: DisplayChoice = .notch
    var overFullScreen = true
    var songPeek = true
    var secondBubble = true

    var order: [String] = []
    var disabled: [String] = ["counter"]
    var custom: [CustomItem] = []
    var selectedPage = ""
    var known: [String] = []            // built-in features seen so far
    var seenVersion = 0                 // Settings opens once after a big update
}

// Add a line here for each new setting.
extension SettingsData {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        if box.contains(.look) {
            box.fill(&look, .look)
        } else if let old = try? Look(from: decoder) {
            look = old      // version 2 kept these values at the top level
        }
        box.fill(&themes, .themes)
        box.fill(&useWhenClosed, .useWhenClosed)
        box.fill(&openWidth, .openWidth)
        box.fill(&openDelay, .openDelay)
        box.fill(&songPeek, .songPeek)
        box.fill(&secondBubble, .secondBubble)
        box.fill(&order, .order)
        box.fill(&disabled, .disabled)
        box.fill(&custom, .custom)
        box.fill(&selectedPage, .selectedPage)
        box.fill(&openMode, .openMode)
        box.fill(&openOnActive, .openOnActive)
        box.fill(&swipeTabs, .swipeTabs)
        box.fill(&display, .display)
        box.fill(&overFullScreen, .overFullScreen)
        box.fill(&known, .known)
        box.fill(&seenVersion, .seenVersion)
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var data: SettingsData {
        didSet { save() }
    }

    private static let key = "settings"
    private var photoCache: [String: NSImage] = [:]

    private var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyIsland", isDirectory: true)
    }

    init() {
        if let saved = UserDefaults.standard.data(forKey: SettingsStore.key),
           let decoded = try? JSONDecoder().decode(SettingsData.self, from: saved) {
            data = decoded
        } else {
            data = SettingsData()
        }
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: SettingsStore.key)
        }
    }

    // MARK: Photo

    func photo(for look: Look) -> NSImage? {
        guard !look.photoFile.isEmpty else { return nil }
        if let cached = photoCache[look.photoFile] { return cached }
        let image = NSImage(contentsOf: folder.appendingPathComponent(look.photoFile))
        photoCache[look.photoFile] = image
        return image
    }

    // Keeps a smaller copy, so the original photo can be moved or deleted.
    func setPhoto(from url: URL) -> Bool {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = NSBitmapImageRep(cgImage: image)
                  .representation(using: .jpeg, properties: [.compressionFactor: 0.88])
        else { return false }
        let name = "background-\(UUID().uuidString).jpg"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try jpeg.write(to: folder.appendingPathComponent(name))
        } catch {
            return false
        }
        let old = data.look.photoFile
        data.look.photoFile = name
        removePhotoIfUnused(old)
        return true
    }

    private func removePhotoIfUnused(_ name: String) {
        guard !name.isEmpty, name != data.look.photoFile,
              !data.themes.contains(where: { $0.look.photoFile == name }) else { return }
        photoCache[name] = nil
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }

    // Version 5 has rounder corners. Built-in themes take their new value.
    func updateCorners() {
        var look = data.look
        for theme in Theme.builtIn {
            look.corner = theme.look.corner
            if look.matches(theme.look) {
                data.look = look
                return
            }
        }
        data.look.corner = max(data.look.corner, 38)
    }

    // MARK: Backup

    func exportSettings(to url: URL) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let encoded = try? encoder.encode(data) else { return false }
        return (try? encoded.write(to: url)) != nil
    }

    // Commands in an imported file start switched off, so nothing runs unseen.
    func importSettings(from url: URL) -> Bool {
        guard let saved = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: saved) as? [String: Any],
              object["look"] != nil,
              var next = try? JSONDecoder().decode(SettingsData.self, from: saved) else { return false }
        for item in next.custom where item.kind == .command && !next.disabled.contains(item.id) {
            next.disabled.append(item.id)
        }
        next.seenVersion = data.seenVersion
        data = next
        return true
    }

    func resetEverything() {
        var next = SettingsData()
        next.known = data.known
        next.seenVersion = data.seenVersion
        next.disabled = defaultsOff
        data = next
    }

    // Built-in features that are off unless switched on. Filled in by FeatureHub.
    var defaultsOff: [String] = []

    // MARK: Themes

    func apply(_ theme: Theme) {
        var next = theme.look
        if next.photoFile.isEmpty { next.photoFile = data.look.photoFile }
        let old = data.look.photoFile
        data.look = next
        removePhotoIfUnused(old)
    }

    func saveTheme(named name: String) {
        var look = data.look
        if look.background != .photo { look.photoFile = "" }
        data.themes.append(Theme(id: UUID().uuidString, name: name, look: look))
    }

    func deleteTheme(_ theme: Theme) {
        data.themes.removeAll { $0.id == theme.id }
        removePhotoIfUnused(theme.look.photoFile)
    }
}
