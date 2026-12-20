// The volume control in twelve styles, and the small volume display beside
// the notch. A theme picks one, or you choose in Appearance > Volume.

import AppKit
import SwiftUI

enum VolumeStyle: String, Codable, CaseIterable {
    case ring, metal, vintage, amp, arc, needle, slider, segments, steps, fader, wheel, dots

    var title: String {
        switch self {
        case .ring: return "Light ring"
        case .metal: return "Hi-Fi metal"
        case .vintage: return "Vintage"
        case .amp: return "Amp dial"
        case .arc: return "Thin arc"
        case .needle: return "Needle meter"
        case .slider: return "Big slider"
        case .segments: return "Segments"
        case .steps: return "Rising steps"
        case .fader: return "Mixer fader"
        case .wheel: return "Thumb wheel"
        case .dots: return "Dot grid"
        }
    }

    enum Drag {
        case turn, across, upright
    }

    // Knobs turn by dragging up or right. The others follow the pointer.
    var drag: Drag {
        switch self {
        case .ring, .metal, .vintage, .amp, .arc, .wheel: return .turn
        case .needle, .segments, .steps: return .across
        case .slider, .fader, .dots: return .upright
        }
    }

    // The colour the style has in real life.
    var ownColor: RGB {
        switch self {
        case .metal: return RGB(0.76, 0.77, 0.79)
        case .vintage: return RGB(0.93, 0.87, 0.73)
        case .needle: return RGB(0.96, 0.91, 0.77)
        case .amp: return RGB(0.10, 0.10, 0.11)
        default: return RGB(0.22, 0.22, 0.23)
        }
    }
}

// What shows beside the notch when the volume changes.
enum VolumeHint: String, Codable, CaseIterable {
    case bar, segments, ring, number

    var title: String {
        switch self {
        case .bar: return "Bar"
        case .segments: return "Segments"
        case .ring: return "Ring"
        case .number: return "Number"
        }
    }
}

struct VolumeHintView: View {
    var level: Double       // 0 to 1
    @Environment(\.look) private var look
    @Environment(\.ink) private var ink

    var body: some View {
        switch look.volumeHint {
        case .bar:
            LevelBar(level: level).frame(width: 46, height: 5)
        case .segments:
            HStack(spacing: 1.5) {
                ForEach(0..<8, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(ink.opacity(Double(index) < (level * 8).rounded() ? 1 : 0.25))
                        .frame(width: 4.4, height: 8)
                }
            }
        case .ring:
            FractionRing(fraction: level, size: 18, line: 3)
        case .number:
            Text("\(Int((level * 100).rounded()))%")
        }
    }
}

// MARK: - The control

// Size of every style, so the page never jumps when you switch.
private let faceSize = CGSize(width: 150, height: 114)

struct VolumeControl: View {
    var level: Double           // 0 to 1
    var isOff: Bool             // muted, or the device has no volume
    var change: (Double) -> Void
    var toggleMute: () -> Void

    @State private var start: Double?
    @State private var lastNotch = -1
    @Environment(\.look) private var look

    var body: some View {
        VolumeFace(style: look.volumeStyle, level: level, isOff: isOff)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: look.volumeStyle.drag == .turn ? 1 : 0)
                    .onChanged { value in dragged(value) }
                    .onEnded { _ in start = nil }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    if look.volumeStyle.drag == .turn { toggleMute() }
                }
            )
            .accessibilityElement()
            .accessibilityLabel("Volume")
            .accessibilityValue(isOff ? "Off" : "\(Int((level * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: change(level + 0.06)
                case .decrement: change(level - 0.06)
                @unknown default: break
                }
            }
    }

    private func dragged(_ value: DragGesture.Value) {
        let next: Double
        switch look.volumeStyle.drag {
        case .turn:
            let from = start ?? level
            start = from
            next = from + Double(value.translation.width - value.translation.height) / 170
        case .across:
            next = Double((value.location.x - 8) / (faceSize.width - 16))
        case .upright:
            next = 1 - Double((value.location.y - 8) / (faceSize.height - 16))
        }
        let safe = min(max(next, 0), 1)
        // A small click on the trackpad at every tenth, like a notched knob.
        let notch = Int((safe * 10).rounded(.down))
        if notch != lastNotch {
            if lastNotch >= 0 {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
            lastNotch = notch
        }
        change(safe)
    }
}

// Draws one style. It does not react to anything, so Settings can use it too.
struct VolumeFace: View {
    var style: VolumeStyle
    var level: Double           // 0 to 1
    var isOff = false

    @Environment(\.look) private var look
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent

    private let sweep = 270.0

    // MARK: Colours

    private var bodyColor: RGB { look.knobUsesOwnColor ? style.ownColor : look.knobColor }

    // Text and marks printed on the control itself.
    private var marking: Color {
        bodyColor.luminance > 0.2 ? Color.black.opacity(0.8) : Color.white.opacity(0.92)
    }

    // Lights on the island, and lights on a dark control.
    private var light: Color {
        if isOff { return Color.gray }
        return look.volumeUsesAccent ? accent : look.volumeColor.color
    }

    private var lamp: Color {
        if isOff { return Color.gray }
        return look.volumeUsesAccent ? look.displayTint : look.volumeColor.color
    }

    private var number: String { "\(Int((level * 100).rounded()))" }
    private var angle: Double { level * sweep - sweep / 2 }

    var body: some View {
        face
            .frame(width: faceSize.width, height: faceSize.height)
            .opacity(isOff ? 0.6 : 1)
    }

    @ViewBuilder
    private var face: some View {
        switch style {
        case .ring: ringFace
        case .metal: metalFace
        case .vintage: vintageFace
        case .amp: ampFace
        case .arc: arcFace
        case .needle: needleFace
        case .slider: sliderFace
        case .segments: segmentsFace
        case .steps: stepsFace
        case .fader: faderFace
        case .wheel: wheelFace
        case .dots: dotsFace
        }
    }

    // MARK: Shared pieces

    // Any body colour, shaded so it looks round.
    private func disc(_ size: CGFloat, raised: Bool = true) -> some View {
        Circle()
            .fill(bodyColor.color)
            .overlay(
                Circle().fill(LinearGradient(
                    colors: raised ? [.white.opacity(0.28), .black.opacity(0.35)]
                        : [.black.opacity(0.28), .white.opacity(0.12)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .frame(width: size, height: size)
    }

    private func percent(_ size: CGFloat, _ color: Color) -> some View {
        Text(look.volumeNumber ? number : "")
            .font(.system(size: size, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
    }

    private func scaleNumbers(radius: CGFloat, size: CGFloat) -> some View {
        ZStack {
            ForEach(0..<11, id: \.self) { index in
                let turn = (Double(index) / 10 * sweep - sweep / 2) * Double.pi / 180
                Text("\(index)")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(ink.opacity(Double(index) <= level * 10 + 0.05 ? 1 : 0.55))
                    .offset(x: CGFloat(sin(turn)) * radius, y: -CGFloat(cos(turn)) * radius)
            }
        }
    }

    // MARK: Knobs

    private var ringFace: some View {
        ZStack {
            ForEach(0..<28, id: \.self) { index in
                let place = Double(index) / 27
                Capsule()
                    .fill(place <= level && level > 0 ? light : ink.opacity(0.2))
                    .frame(width: 2.5, height: 8)
                    .offset(y: -52)
                    .rotationEffect(.degrees(place * sweep - sweep / 2))
            }
            disc(80).shadow(color: .black.opacity(0.5), radius: 6, y: 4)
            disc(68, raised: false)
            Capsule().fill(lamp)
                .frame(width: 4, height: 14)
                .offset(y: -24)
                .rotationEffect(.degrees(angle))
            percent(18, marking)
        }
    }

    private var metalFace: some View {
        ZStack {
            ForEach(0..<21, id: \.self) { index in
                let place = Double(index) / 20
                let isLong = index % 2 == 0
                Capsule()
                    .fill(place <= level + 0.001 ? light : ink.opacity(0.35))
                    .frame(width: isLong ? 2 : 1.2, height: isLong ? 8 : 5)
                    .offset(y: -52)
                    .rotationEffect(.degrees(place * sweep - sweep / 2))
            }
            // The ribbed edge for your fingers.
            disc(88).shadow(color: .black.opacity(0.5), radius: 6, y: 4)
            Circle().stroke(Color.black.opacity(0.35), style: StrokeStyle(lineWidth: 5, dash: [1.4, 2.1]))
                .frame(width: 82, height: 82)
                .rotationEffect(.degrees(angle))
            // Brushed metal catches the light in streaks that stay still.
            Circle().fill(bodyColor.color)
                .overlay(Circle().fill(AngularGradient(
                    colors: [.white.opacity(0.55), .black.opacity(0.16), .white.opacity(0.4), .black.opacity(0.2),
                             .white.opacity(0.55), .black.opacity(0.16), .white.opacity(0.4), .black.opacity(0.2),
                             .white.opacity(0.55)],
                    center: .center)))
                .frame(width: 74, height: 74)
            Circle().fill(Color.black.opacity(0.55))
                .overlay(Circle().fill(light).padding(2))
                .frame(width: 9, height: 9)
                .offset(y: -28)
                .rotationEffect(.degrees(angle))
            percent(17, marking)
        }
    }

    private var vintageFace: some View {
        ZStack {
            scaleNumbers(radius: 51, size: 10)
            ZStack {
                ScallopedCircle(lobes: 9, depth: 1.6)
                    .fill(bodyColor.color)
                    .overlay(ScallopedCircle(lobes: 9, depth: 1.6).stroke(Color.black.opacity(0.3), lineWidth: 1))
                    .frame(width: 82, height: 82)
                Capsule().fill(look.needleColor.color)
                    .frame(width: 4, height: 24)
                    .offset(y: -25)
            }
            .rotationEffect(.degrees(angle))
            .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
            Circle().fill(LinearGradient(colors: [.white.opacity(0.4), .black.opacity(0.14)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 42, height: 42)
            percent(15, marking)
        }
    }

    // The numbers are on the skirt and turn with it. The mark at the top stays.
    private var ampFace: some View {
        ZStack {
            disc(106).shadow(color: .black.opacity(0.5), radius: 5, y: 3)
            ForEach(0..<11, id: \.self) { index in
                Text("\(index)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(marking)
                    .offset(y: -43)
                    .rotationEffect(.degrees((Double(index) / 10 - level) * sweep))
            }
            Circle().fill(AngularGradient(
                colors: [Color(white: 0.95), Color(white: 0.6), Color(white: 0.9), Color(white: 0.55),
                         Color(white: 0.95)],
                center: .center))
                .frame(width: 58, height: 58)
            percent(16, .black.opacity(0.8))
            Triangle().fill(light)
                .frame(width: 11, height: 8)
                .offset(y: -55)
                .shadow(color: .black.opacity(0.5), radius: 1)
        }
    }

    private var arcFace: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(ink.opacity(0.18), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: CGFloat(0.75 * level))
                .stroke(AngularGradient(colors: [light.opacity(0.45), light], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(270 * max(level, 0.01))),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(135))
            Text(look.volumeNumber ? number : "")
                .font(.system(size: 36, weight: .light).monospacedDigit())
            Image(systemName: isOff ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13))
                .foregroundStyle(light)
                .offset(y: 40)
        }
        .padding(6)
        .frame(width: 112, height: 112)
    }

    private var wheelFace: some View {
        HStack(spacing: 16) {
            Canvas { context, size in
                let middle = Double(size.height) / 2
                let ribs = 26
                for index in 0..<ribs {
                    let turn = (Double(index) / Double(ribs) + level * 0.9) * 2 * Double.pi
                    let facing = cos(turn)
                    if facing <= 0.05 { continue }
                    let y = middle - sin(turn) * middle
                    let rib = CGRect(x: 4, y: y - 1.6 * facing, width: Double(size.width) - 8, height: 3.2 * facing)
                    context.fill(Path(roundedRect: rib, cornerRadius: 1), with: .color(.black.opacity(0.5 * facing)))
                }
            }
            .frame(width: 58, height: 106)
            .background(bodyColor.color)
            .overlay(LinearGradient(
                colors: [.black.opacity(0.6), .white.opacity(0.22), .black.opacity(0.6)],
                startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ink.opacity(0.25), lineWidth: 1))
            .overlay(alignment: .trailing) {
                Triangle().fill(light)
                    .frame(width: 10, height: 8)
                    .rotationEffect(.degrees(90))
                    .offset(x: 13)
            }
            Text(look.volumeNumber ? number : "")
                .font(.system(size: 30, weight: .light).monospacedDigit())
                .frame(width: 56)
        }
    }

    // MARK: Meters and sliders

    private var needleFace: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(bodyColor.color)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(RadialGradient(colors: [.white.opacity(0.35), .black.opacity(0.16)],
                                             center: .bottom, startRadius: 10, endRadius: 120))
                )
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.35), lineWidth: 1.5))
            ZStack(alignment: .bottom) {
                ForEach(0..<21, id: \.self) { index in
                    let place = Double(index) / 20
                    let isLong = index % 5 == 0
                    Rectangle()
                        .fill(place > 0.79 ? look.needleColor.color : marking)
                        .frame(width: isLong ? 2 : 1, height: isLong ? 10 : 6)
                        .frame(height: 84, alignment: .top)
                        .rotationEffect(.degrees(place * 96 - 48), anchor: .bottom)
                }
                Capsule()
                    .fill(marking)
                    .frame(width: 2, height: 76)
                    .rotationEffect(.degrees(level * 96 - 48), anchor: .bottom)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, x: 1, y: 2)
                    .animation(.spring(response: 0.35, dampingFraction: 0.6), value: level)
            }
            .offset(y: 4)
            HStack {
                percent(12, marking)
                Spacer()
                Text("VOL").font(.system(size: 11, weight: .bold)).foregroundStyle(marking)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 9)
            UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                .fill(Color.black.opacity(0.75))
                .frame(width: 30, height: 15)
        }
        .frame(width: 150, height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var sliderFace: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(ink.opacity(0.18))
            Rectangle().fill(light).frame(height: max(CGFloat(level) * 114, 0))
            VStack {
                percent(15, level > 0.82 ? onLight : ink)
                Spacer()
                Image(systemName: isOff || level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(level > 0.22 ? onLight : ink)
            }
            .padding(.vertical, 13)
        }
        .frame(width: 62, height: 114)
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
    }

    // Readable on top of the light colour.
    private var onLight: Color {
        let color = look.volumeUsesAccent ? look.accent : look.volumeColor
        return isOff || color.luminance > 0.18 ? .black : .white
    }

    private var segmentsFace: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: isOff || level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 17))
                Spacer()
                Text(look.volumeNumber ? number : "")
                    .font(.system(size: 30, weight: .light).monospacedDigit())
            }
            HStack(spacing: 2.5) {
                ForEach(0..<16, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Double(index) < (level * 16).rounded() ? light : ink.opacity(0.18))
                }
            }
            .frame(height: 24)
        }
        .padding(.horizontal, 8)
    }

    private var stepsFace: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<12, id: \.self) { index in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Double(index) < (level * 12).rounded() ? light : ink.opacity(0.18))
                    .frame(height: 16 + CGFloat(index) * 7.6)
            }
        }
        .frame(height: 100, alignment: .bottom)
        .padding(.horizontal, 8)
        .overlay(alignment: .topLeading) {
            Text(look.volumeNumber ? number : "")
                .font(.system(size: 30, weight: .light).monospacedDigit())
                .padding(.leading, 8)
        }
    }

    private var faderFace: some View {
        HStack(spacing: 14) {
            VStack(alignment: .trailing, spacing: 0) {
                ForEach(0..<6, id: \.self) { index in
                    Text("\(10 - index * 2)").font(.system(size: 9, weight: .semibold)).opacity(0.75)
                    if index < 5 { Spacer(minLength: 0) }
                }
            }
            .frame(width: 14, height: 106)
            ZStack(alignment: .top) {
                Capsule().fill(Color.black.opacity(0.6))
                    .overlay(Capsule().strokeBorder(ink.opacity(0.25), lineWidth: 1))
                    .frame(width: 7, height: 110)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(bodyColor.color)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.45), .black.opacity(0.1),
                                                          .black.opacity(0.1), .white.opacity(0.2)],
                                                 startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(Rectangle().fill(lamp).frame(height: 2.5))
                    .frame(width: 44, height: 24)
                    .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                    .offset(y: CGFloat(1 - level) * 88)
            }
            .frame(width: 46, height: 112)
            VStack(spacing: 2.5) {
                ForEach(0..<14, id: \.self) { index in
                    let place = Double(13 - index) / 14
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(place < level ? (place > 0.84 ? look.needleColor.color : light) : ink.opacity(0.15))
                }
            }
            .frame(width: 13, height: 108)
        }
    }

    private var dotsFace: some View {
        let lit = Int((level * 100).rounded())
        return VStack(spacing: 3.4) {
            ForEach(0..<10, id: \.self) { row in
                HStack(spacing: 3.4) {
                    ForEach(0..<10, id: \.self) { column in
                        Circle().fill((9 - row) * 10 + column < lit ? light : ink.opacity(0.16))
                    }
                }
            }
        }
        .frame(width: 112, height: 112)
    }
}

// MARK: - Shapes

struct Triangle: Shape {
    // Points down.
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct ScallopedCircle: Shape {
    var lobes: Int
    var depth: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let base = min(rect.width, rect.height) / 2 - depth
        var path = Path()
        for step in 0...180 {
            let turn = Double(step) / 180 * 2 * Double.pi
            let radius = base + depth * CGFloat(cos(turn * Double(lobes)))
            let point = CGPoint(x: center.x + radius * CGFloat(sin(turn)),
                                y: center.y - radius * CGFloat(cos(turn)))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
