// Music player styles: how the Music page looks. A theme can pick one.
// The moving bars follow play and pause. They do not measure the sound.

import AppKit
import SwiftUI

enum PlayerStyle: String, Codable, CaseIterable {
    case modern, cassette, vinyl, stereo

    var title: String {
        switch self {
        case .modern: return "Modern"
        case .cassette: return "Cassette"
        case .vinyl: return "Record player"
        case .stereo: return "Car stereo"
        }
    }
}

private struct PlayerStyleKey: EnvironmentKey {
    static let defaultValue = PlayerStyle.modern
}

extension EnvironmentValues {
    var playerStyle: PlayerStyle {
        get { self[PlayerStyleKey.self] }
        set { self[PlayerStyleKey.self] = newValue }
    }
}

// Turns with the song, and stops where it is when the song pauses.
struct Spinning<Content: View>: View {
    var track: Track
    var turnsPerSecond: Double
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !track.isPlaying || reduceMotion)) { timeline in
            content().rotationEffect(.degrees(angle(at: timeline.date)))
        }
    }

    private func angle(at date: Date) -> Double {
        let turns = track.elapsed(at: date) * turnsPerSecond
        return (turns * 360).truncatingRemainder(dividingBy: 360)
    }
}

struct TransportButtons: View {
    var isPlaying: Bool
    var spacing: CGFloat = 14
    var control: (String) -> Void

    var body: some View {
        HStack(spacing: spacing) {
            button("backward.fill", size: 18, label: "Previous track", command: "previous track")
            button(isPlaying ? "pause.fill" : "play.fill", size: 25,
                   label: isPlaying ? "Pause" : "Play", command: "playpause")
            button("forward.fill", size: 18, label: "Next track", command: "next track")
        }
    }

    private func button(_ icon: String, size: CGFloat, label: String, command: String) -> some View {
        Button {
            control(command)
        } label: {
            Image(systemName: icon)
                .font(.system(size: size))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 34)
        }
        .buttonStyle(IslandButtonStyle(lifts: true))
        .accessibilityLabel(label)
    }
}

// A picture on the left, the song and its controls on the right.
struct PicturePlayer<Picture: View>: View {
    @ObservedObject var feature: MusicFeature
    var track: Track
    @ViewBuilder var picture: () -> Picture

    var body: some View {
        HStack(spacing: 20) {
            picture()
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(track.artist).font(.system(size: 13)).lineLimit(1).opacity(0.7).padding(.top, 2)
                Spacer(minLength: 6)
                ProgressLine(track: track) { feature.seek(to: $0) }
                Spacer(minLength: 4)
                TransportButtons(isPlaying: track.isPlaying) { feature.control($0) }
                    .frame(maxWidth: .infinity)
            }
            .frame(height: 112)
        }
    }
}

// MARK: - Record

struct RecordPicture: View {
    var track: Track
    var image: NSImage?
    private let size: CGFloat = 112

    var body: some View {
        ZStack {
            Circle().fill(Color(.sRGB, red: 0.05, green: 0.05, blue: 0.06, opacity: 1))
            Canvas { context, area in
                let center = CGPoint(x: area.width / 2, y: area.height / 2)
                for step in 0..<9 {
                    let radius = 26 + CGFloat(step) * 3.2
                    let ring = CGRect(x: center.x - radius, y: center.y - radius,
                                      width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(0.07)), lineWidth: 0.8)
                }
            }
            // The light on a record stays still while the record turns.
            Circle().fill(AngularGradient(
                colors: [.white.opacity(0), .white.opacity(0.16), .white.opacity(0),
                         .white.opacity(0), .white.opacity(0.16), .white.opacity(0)],
                center: .center))
            Spinning(track: track, turnsPerSecond: 0.55) {
                Artwork(image: image, size: 46).clipShape(Circle())
            }
            Circle().fill(Color.black).frame(width: 6, height: 6)
            Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) { arm }
        .padding(.trailing, 14)
        .accessibilityHidden(true)
    }

    private var arm: some View {
        let progress = track.duration > 0 ? track.elapsed(at: Date()) / track.duration : 0
        return ZStack(alignment: .top) {
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.62)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 3.5, height: 74)
            Circle().fill(Color(white: 0.78)).frame(width: 14, height: 14)
            RoundedRectangle(cornerRadius: 1.5).fill(Color(white: 0.85))
                .frame(width: 8, height: 13)
                .offset(y: 64)
        }
        .rotationEffect(.degrees(track.isPlaying ? 20 + progress * 14 : 2), anchor: .top)
        .animation(.spring(response: 0.7, dampingFraction: 0.8), value: track.isPlaying)
        .offset(x: 13, y: 2)
    }
}

// MARK: - Cassette

struct CassettePicture: View {
    var track: Track
    @Environment(\.accent) private var accent

    private let paper = Color(.sRGB, red: 0.95, green: 0.92, blue: 0.84, opacity: 1)

    var body: some View {
        let progress = track.duration > 0 ? track.elapsed(at: Date()) / track.duration : 0
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.26), Color(white: 0.16)],
                                     startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            VStack(spacing: 0) {
                label(progress)
                foot
            }
            .padding(.top, 9)
        }
        .frame(width: 176, height: 112)
        .accessibilityHidden(true)
    }

    private func label(_ progress: Double) -> some View {
        VStack(spacing: 5) {
            Text(track.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.85))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                VStack(spacing: 3) {
                    Rectangle().fill(accent).frame(height: 9)
                    Rectangle().fill(accent.opacity(0.65)).frame(height: 9)
                    Rectangle().fill(accent.opacity(0.35)).frame(height: 9)
                }
                window(progress)
            }
        }
        .padding(.vertical, 6)
        .frame(width: 156, height: 72)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(paper))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // Tape moves from the left reel to the right one.
    private func window(_ progress: Double) -> some View {
        HStack(spacing: 26) {
            reel(tape: 30 - 10 * progress)
            reel(tape: 20 + 10 * progress)
        }
        .frame(width: 100, height: 32)
        .background(Capsule().fill(Color(white: 0.1)))
        .clipShape(Capsule())
    }

    private func reel(tape: Double) -> some View {
        ZStack {
            Circle().fill(Color(.sRGB, red: 0.30, green: 0.20, blue: 0.15, opacity: 1))
                .frame(width: CGFloat(tape), height: CGFloat(tape))
            Spinning(track: track, turnsPerSecond: 0.4) {
                ZStack {
                    Circle().fill(Color(white: 0.92)).frame(width: 18, height: 18)
                    ForEach(0..<3, id: \.self) { index in
                        Capsule().fill(Color(white: 0.1))
                            .frame(width: 2.5, height: 14)
                            .rotationEffect(.degrees(Double(index) * 60))
                    }
                    Circle().fill(Color(white: 0.92)).frame(width: 7, height: 7)
                }
            }
        }
        .frame(width: 30, height: 30)
    }

    private var foot: some View {
        HStack(spacing: 12) {
            ForEach(0..<5, id: \.self) { index in
                Circle().fill(Color.black.opacity(0.55))
                    .frame(width: index % 2 == 0 ? 5 : 7, height: index % 2 == 0 ? 5 : 7)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Car stereo

struct StereoPlayer: View {
    @ObservedObject var feature: MusicFeature
    var track: Track
    @Environment(\.accent) private var accent

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(track.title.uppercased())
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    Text(track.artist.uppercased())
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .opacity(0.75)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                SpectrumBars(color: readable, moves: track.isPlaying)
                    .frame(width: 132, height: 42)
            }
            .foregroundStyle(readable)
            .padding(.horizontal, 14)
            .frame(height: 62)
            .modifier(DisplayGlass(tint: readable))
            HStack(spacing: 16) {
                TransportButtons(isPlaying: track.isPlaying, spacing: 2) { feature.control($0) }
                ProgressLine(track: track) { feature.seek(to: $0) }
            }
        }
    }

    private var readable: Color { displayColor(accent) }
}

// The screen of a stereo is always dark, so a dark accent turns into amber.
func displayColor(_ accent: Color) -> Color {
    RGB(accent).luminance < 0.2 ? Color(.sRGB, red: 1, green: 0.68, blue: 0.26, opacity: 1) : accent
}

struct DisplayGlass: ViewModifier {
    var tint: Color

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.sRGB, red: 0.02, green: 0.03, blue: 0.035, opacity: 1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [tint.opacity(0.14), tint.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
    }
}

struct SpectrumBars: View {
    var color: Color
    var moves: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let columns = 12
    private static let rows = 7

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !moves || reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let width = size.width / CGFloat(SpectrumBars.columns)
                let height = size.height / CGFloat(SpectrumBars.rows)
                for column in 0..<SpectrumBars.columns {
                    let lit = level(column, at: time)
                    for row in 0..<SpectrumBars.rows {
                        let cell = CGRect(x: CGFloat(column) * width,
                                          y: size.height - CGFloat(row + 1) * height,
                                          width: width - 2.5, height: height - 2)
                        let strength = row < lit ? 1.0 : 0.13
                        context.fill(Path(roundedRect: cell, cornerRadius: 1), with: .color(color.opacity(strength)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func level(_ column: Int, at time: Double) -> Int {
        guard moves else { return 1 }
        let place = Double(column)
        let slow = abs(sin(time * 2.1 + place * 0.9))
        let quick = abs(sin(time * 6.3 + place * 2.3))
        let lean = 1.0 - place / Double(SpectrumBars.columns) * 0.4
        let amount = (0.45 * slow + 0.55 * quick) * lean
        return max(1, Int((amount * Double(SpectrumBars.rows)).rounded(.up)))
    }
}
