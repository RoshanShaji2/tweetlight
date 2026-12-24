// The island itself: its shape, the closed view and the open view.

import AppKit
import Combine
import SwiftUI

enum IslandLayout {
    static let pageHeight: CGFloat = 148                        // below the notch
    static let peekHeight: CGFloat = 44                         // the drop-down message
    static let maxOpenWidth: CGFloat = 660
    static let pillSize = CGSize(width: 170, height: 28)        // Macs without a notch
}

@MainActor
final class IslandState: ObservableObject {
    @Published var isOpen = false
    @Published var isDropTarget = false
    @Published var canAirDrop = false       // files are over the island and AirDrop is on
    @Published var dropOnAirDrop = false    // they are over the AirDrop half
    @Published var isHinting = false        // the pointer just arrived
    @Published var notch = IslandLayout.pillSize
    @Published var hasNotch = false
    var openSettings: () -> Void = {}

    let store: SettingsStore
    let hub: FeatureHub

    init(store: SettingsStore, hub: FeatureHub) {
        self.store = store
        self.hub = hub
    }

    // MARK: What is on show

    // The preview in Settings uses samples when nothing is happening.
    var isPreview = false
    @Published var previewPage: String?
    @Published var previewPeek = false
    @Published var previewVolume = false

    private let sampleStart = Date()
    private let sampleColor = Color(hue: 0.95, saturation: 0.6, brightness: 1)

    var compactItem: CompactItem? {
        if isPreview && previewVolume {
            return CompactItem(icon: "speaker.wave.2.fill", level: 0.65)
        }
        if let item = hub.compactItem { return item }
        guard isPreview else { return nil }
        return CompactItem(icon: "music.note", color: sampleColor, animated: true)
    }

    var bubbleItem: CompactItem? {
        if let item = hub.bubbleItem { return item }
        guard isPreview, store.data.secondBubble else { return nil }
        return CompactItem(icon: "timer", from: sampleStart, until: sampleStart.addingTimeInterval(1500))
    }

    var peek: Peek? {
        guard isPreview else { return hub.peek }
        return previewPeek && store.data.songPeek ? Peek(title: "Song title", subtitle: "Artist") : nil
    }

    var page: Feature? {
        if isPreview, let chosen = hub.ordered.first(where: { $0.id == previewPage }) { return chosen }
        return hub.currentPage
    }

    var glow: Color? {
        if let color = page?.glow { return color }
        return isPreview && page?.id == "music" ? sampleColor : nil
    }

    func select(_ feature: Feature) {
        if isPreview {
            previewPage = feature.id
            hub.previewFeature = feature
        } else {
            store.data.selectedPage = feature.id
        }
    }

    // Without a notch the island floats just below the edge of the screen.
    var topGap: CGFloat { hasNotch ? 0 : 5 }

    var size: CGSize {
        if isOpen {
            return CGSize(width: CGFloat(store.data.openWidth), height: notch.height + IslandLayout.pageHeight)
        }
        let wing = compactItem?.wing ?? 0
        let width = notch.width + wing * 2
        if peek != nil {
            return CGSize(width: max(width, 340), height: notch.height + IslandLayout.peekHeight)
        }
        if isHinting { return CGSize(width: width + 12, height: notch.height + 4) }
        return CGSize(width: width, height: notch.height)
    }
}

struct IslandShape: Shape {
    var flare: CGFloat              // curve where the island meets the top of the screen
    var corner: CGFloat
    var floating = false            // rounded on all sides, for screens without a notch

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, corner) }
        set {
            flare = newValue.first
            corner = newValue.second
        }
    }

    // Points of a smooth corner, as used by Apple: how far along the edge
    // coming in and the edge going out, for a radius of 1.
    private static let smooth: [(CGFloat, CGFloat)] = [
        (1.5287, 0), (1.0885, 0), (0.8684, 0), (0.6315, 0.0749),
        (0.3728, 0.1691), (0.1691, 0.3728), (0.0749, 0.6315),
        (0, 0.8684), (0, 1.0885), (0, 1.5287)
    ]

    func path(in rect: CGRect) -> Path {
        if floating {
            return Path(roundedRect: rect, cornerRadius: min(corner, rect.height / 2), style: .continuous)
        }
        let left = rect.minX + flare
        let right = rect.maxX - flare
        let radius = max(min(corner, (rect.height - flare) / 1.5287, (right - left) / 3.06), 0)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + flare),
                          control: CGPoint(x: left, y: rect.minY))
        addCorner(to: &path, at: CGPoint(x: left, y: rect.maxY), radius: radius,
                  incoming: CGVector(dx: 0, dy: -1), outgoing: CGVector(dx: 1, dy: 0))
        addCorner(to: &path, at: CGPoint(x: right, y: rect.maxY), radius: radius,
                  incoming: CGVector(dx: -1, dy: 0), outgoing: CGVector(dx: 0, dy: -1))
        path.addLine(to: CGPoint(x: right, y: rect.minY + flare))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }

    private func addCorner(to path: inout Path, at corner: CGPoint, radius: CGFloat,
                           incoming: CGVector, outgoing: CGVector) {
        let points: [CGPoint] = IslandShape.smooth.map { along, across in
            let x = corner.x + (incoming.dx * along + outgoing.dx * across) * radius
            let y = corner.y + (incoming.dy * along + outgoing.dy * across) * radius
            return CGPoint(x: x, y: y)
        }
        path.addLine(to: points[0])
        path.addCurve(to: points[3], control1: points[1], control2: points[2])
        path.addCurve(to: points[6], control1: points[4], control2: points[5])
        path.addCurve(to: points[9], control1: points[7], control2: points[8])
    }
}

// Content comes into focus as the island grows, and blurs away as it shrinks.
struct SoftAppear: ViewModifier {
    var hidden: Bool

    func body(content: Content) -> some View {
        content
            .blur(radius: hidden ? 6 : 0)
            .scaleEffect(hidden ? 0.92 : 1, anchor: .top)
            .opacity(hidden ? 0 : 1)
    }
}

extension AnyTransition {
    static var soft: AnyTransition {
        .modifier(active: SoftAppear(hidden: true), identity: SoftAppear(hidden: false))
    }
}

struct IslandView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var store: SettingsStore
    @ObservedObject var hub: FeatureHub
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: Animation? {
        if reduceMotion { return nil }
        let pace = max(look.speed, 0.2)
        return state.isOpen ? .spring(response: 0.34 / pace, dampingFraction: 1 - look.bounce)
            : .spring(response: 0.28 / pace, dampingFraction: max(1 - look.bounce, 0.86))
    }

    private var look: Look { store.data.look }

    // Glass is a separate macOS blur layer, and while closed it covered what is shown
    // beside the notch. So closed with Glass, the island is plain black, like an iPhone's.
    // The same goes for the drop halves while files are dragged over it.
    private var showsBackground: Bool {
        if look.background == .glass { return state.isOpen && !state.isDropTarget }
        return state.isOpen || store.data.useWhenClosed
    }

    private var ink: Color {
        showsBackground ? look.ink : .white
    }

    private var accent: Color {
        showsBackground ? look.accent.color : look.accentOnBlack
    }

    private var shape: IslandShape {
        let floating = !state.hasNotch
        if state.isOpen {
            return IslandShape(flare: CGFloat(look.flare), corner: CGFloat(look.corner), floating: floating)
        }
        return IslandShape(flare: CGFloat(look.flare) / 2,
                           corner: state.peek == nil ? CGFloat(look.closedCorner) : 24, floating: floating)
    }

    // Light from the album cover, behind the open page.
    private var glow: Color? {
        guard state.isOpen, look.glow, look.hasLightInk else { return nil }
        return state.glow
    }

    var body: some View {
        let size = state.size
        let bubble = state.isOpen || state.peek != nil ? nil : state.bubbleItem
        ZStack(alignment: .top) {
            island(size)
            if let bubble {
                BubbleView(item: bubble, size: state.notch.height - 5)
                    .offset(x: size.width / 2 + state.notch.height / 2 + 2, y: 2)
                    .transition(.scale(scale: 0.2, anchor: .leading).combined(with: .opacity))
            }
        }
        .foregroundStyle(ink)
        .environment(\.ink, ink)
        .environment(\.accent, accent)
        .environment(\.look, look)
        .environment(\.isPreview, state.isPreview)
        .environment(\.onAccent, look.accent.luminance > 0.18 ? .black : .white)
        .environment(\.colorScheme, !showsBackground || look.hasLightInk ? .dark : .light)
        .animation(motion, value: size)
        .animation(motion, value: state.isOpen)
        .animation(motion, value: bubble)
        .animation(.easeInOut(duration: 0.5), value: glow)
        .padding(.top, state.topGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }

    private var lifted: Bool { state.isOpen || state.peek != nil }

    private func island(_ size: CGSize) -> some View {
        ZStack(alignment: .top) {
            Color.black
            if showsBackground {
                // Always drawn at full size and cut to shape. Redrawing it for every
                // step of the opening animation would make that stutter.
                IslandBackground(look: look, photo: store.photo(for: look), moves: state.isOpen)
                    .frame(width: CGFloat(store.data.openWidth),
                           height: state.notch.height + IslandLayout.pageHeight)
            }
            if let glow {
                RadialGradient(colors: [glow.opacity(look.glowStrength), glow.opacity(0)],
                               center: UnitPoint(x: 0.12, y: 0.45),
                               startRadius: 0, endRadius: size.width * 0.62)
                    .transition(.opacity)
            }
            content
            if state.isOpen && state.canAirDrop {
                DropChoice(sendsWithAirDrop: state.dropOnAirDrop, hasShelf: hub.filesFeature != nil)
                    .padding(.top, state.notch.height + 8)
                    .padding([.horizontal, .bottom], 14)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .background {
            // Glass needs to see the desktop, so it gets no shadow.
            if look.background != .glass {
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(lifted ? look.shadow : 0), radius: 16, y: 8)
            }
        }
        .overlay {
            if showsBackground && look.outline > 0 {
                shape.stroke(look.outlineTint.opacity(look.outline), lineWidth: CGFloat(look.outlineWidth))
            } else if lifted {
                // A faint edge, so black stands out on dark wallpapers.
                shape.stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.16)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
        .overlay {
            if state.isDropTarget {
                shape.stroke(accent, lineWidth: 3)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if state.isOpen {
            OpenView(state: state, store: store, hub: hub)
                .fontDesign(look.font.design)
                .transition(reduceMotion || !look.softFocus ? .opacity : .soft)
        } else {
            VStack(spacing: 0) {
                CompactView(item: state.compactItem, height: state.notch.height)
                if let peek = state.peek {
                    PeekView(peek: peek).transition(reduceMotion ? .opacity : .soft)
                }
            }
            .transition(.opacity)
        }
    }
}

// MARK: - Closed

struct CompactView: View {
    var item: CompactItem?
    var height: CGFloat
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 0) {
            if let item {
                leading(item)
                Spacer(minLength: 0)
                trailing(item)
            }
        }
        .font(.system(size: 13, weight: .semibold).monospacedDigit())
        .padding(.horizontal, 14)
        .frame(height: height)
    }

    @ViewBuilder
    private func leading(_ item: CompactItem) -> some View {
        if item.animated && item.image != nil {
            Artwork(image: item.image, size: 22)
        } else if let from = item.from, let until = item.until {
            ProgressRing(from: from, until: until, size: 18, line: 3)
        } else if let fraction = item.fraction {
            FractionRing(fraction: fraction, size: 18, line: 3)
        } else {
            Image(systemName: item.icon).foregroundStyle(item.color ?? accent)
        }
    }

    @ViewBuilder
    private func trailing(_ item: CompactItem) -> some View {
        if item.animated {
            WaveBars(album: item.color, height: 16)
        } else if let level = item.level {
            VolumeHintView(level: level)
        } else if let end = item.until {
            CountdownText(end: end).foregroundStyle(item.color ?? accent)
        } else {
            Text(item.text)
                .lineLimit(1)
                .frame(maxWidth: item.wing - 22, alignment: .trailing)
        }
    }
}

// The small circle for a second activity.
struct BubbleView: View {
    var item: CompactItem
    var size: CGFloat
    @Environment(\.accent) private var accent

    var body: some View {
        ZStack {
            Circle().fill(Color.black)
            if item.animated && item.image != nil {
                Artwork(image: item.image, size: size * 0.62)
            } else if let from = item.from, let until = item.until {
                ProgressRing(from: from, until: until, size: size * 0.58, line: 3)
            } else if let fraction = item.fraction {
                FractionRing(fraction: fraction, size: size * 0.58, line: 3)
            } else {
                Image(systemName: item.icon)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(item.color ?? accent)
            }
        }
        .frame(width: size, height: size)
    }
}

struct PeekView: View {
    var peek: Peek

    var body: some View {
        HStack(spacing: 6) {
            Text(peek.title).font(.system(size: 13.5, weight: .semibold))
            if !peek.subtitle.isEmpty {
                Text(peek.subtitle).font(.system(size: 13.5, weight: .medium)).opacity(0.65)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
        .frame(height: IslandLayout.peekHeight)
    }
}

// MARK: - Open

struct OpenView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var store: SettingsStore
    @ObservedObject var hub: FeatureHub
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .frame(height: state.notch.height)
            ZStack(alignment: .leading) { page }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.top, 10)
                .padding(.bottom, 20)
                .padding(.horizontal, 6)
        }
        .padding(.horizontal, 26)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82),
                   value: state.page?.id)
        .frame(width: CGFloat(store.data.openWidth),
               height: state.notch.height + IslandLayout.pageHeight)
    }

    @ViewBuilder
    private var page: some View {
        if let feature = state.page {
            feature.page()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .id(feature.id)
                .transition(reduceMotion || !look.softFocus ? .opacity : .soft)
        } else {
            Text("All features are off. Turn one on in Settings.")
                .font(.system(size: 13))
        }
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            ScrollViewReader { scroller in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 1) {
                        ForEach(hub.pages, id: \.id) { feature in
                            tab(feature).id(feature.id)
                        }
                    }
                }
                .onAppear { scroller.scrollTo(state.page?.id ?? "") }
                .onChange(of: state.page?.id ?? "") { _, page in
                    withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo(page, anchor: .center) }
                }
            }
            .frame(height: 24)
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: state.notch.width)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ForEach(hub.active.filter { $0.hasBadge }, id: \.id) { feature in
                    feature.badge()
                }
                Button {
                    state.openSettings()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel("Settings")
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func tab(_ feature: Feature) -> some View {
        let selected = state.page === feature
        return Button {
            state.select(feature)
        } label: {
            Image(systemName: feature.icon)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 27, height: 23)
                .opacity(selected ? 1 : 0.6)
                .background {
                    if selected && look.tabMark == .pill {
                        RoundedRectangle(cornerRadius: look.buttonShape.radius(for: 23), style: .continuous)
                            .fill(ink.opacity(0.2))
                            .matchedGeometryEffect(id: "selected", in: tabs)
                    }
                }
                .overlay(alignment: .bottom) {
                    if selected && look.tabMark == .line {
                        Capsule().fill(accent)
                            .frame(width: 14, height: 2.5)
                            .matchedGeometryEffect(id: "line", in: tabs)
                    }
                }
        }
        .buttonStyle(IslandButtonStyle())
        .help(feature.name)
        .contextMenu {
            Button("Move Left") { hub.move(feature, by: -1, amongTabs: true) }
                .disabled(!hub.canMove(feature, by: -1, amongTabs: true))
            Button("Move Right") { hub.move(feature, by: 1, amongTabs: true) }
                .disabled(!hub.canMove(feature, by: 1, amongTabs: true))
            Button("Hide This Tab") { hub.setTab(feature, shown: false) }
                .disabled(hub.pages.count < 2)
            Divider()
            Button("Arrange Tabs…") { state.openSettings() }
        }
        .accessibilityLabel(feature.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Parts you can reuse in your own features

struct IslandButtonStyle: ButtonStyle {
    var lifts = false           // grows a little under the pointer

    func makeBody(configuration: Configuration) -> some View {
        PressableLabel(configuration: configuration, lifts: lifts)
    }
}

private struct PressableLabel: View {
    let configuration: ButtonStyleConfiguration
    var lifts: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scale: CGFloat {
        if reduceMotion { return 1 }
        if configuration.isPressed { return lifts ? 0.92 : 0.98 }
        return lifts && hovering ? 1.05 : 1
    }

    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
            .scaleEffect(scale)
            .animation(.spring(response: 0.26, dampingFraction: 0.68), value: scale)
            .onHover { hovering = $0 }
    }
}

struct PillButton: View {
    var title: String
    var filled = false          // the main button of a page
    var action: () -> Void
    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent
    @Environment(\.onAccent) private var onAccent
    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: look.buttonShape.radius(for: 34), style: .continuous)
                        .fill(filled ? accent : ink.opacity(look.buttonFill))
                )
                .foregroundStyle(filled ? onAccent : ink)
        }
        .buttonStyle(IslandButtonStyle(lifts: true))
    }
}

// The large round buttons from the iPhone timer and call screens.
struct CircleButton: View {
    var icon: String
    var label: String
    var tint: Color?            // nil gives a neutral button
    var action: () -> Void
    @Environment(\.ink) private var ink
    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(tint ?? ink)
                .frame(width: 54, height: 54)
                .background(
                    RoundedRectangle(cornerRadius: look.buttonShape.radius(for: 54), style: .continuous)
                        .fill((tint ?? ink).opacity(tint == nil ? look.buttonFill : 0.28))
                )
        }
        .buttonStyle(IslandButtonStyle(lifts: true))
        .accessibilityLabel(label)
        .help(label)
    }
}

// An icon, a title and a line of help, for pages with nothing to show yet.
struct MessagePage: View {
    var icon: String
    var title: String
    var detail: String
    var buttonTitle = ""
    var action: () -> Void = {}
    @Environment(\.ink) private var ink

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .frame(width: 54, height: 54)
                .background(Circle().fill(ink.opacity(0.13)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13)).opacity(0.7).lineLimit(2)
            }
            Spacer(minLength: 0)
            if !buttonTitle.isEmpty {
                PillButton(title: buttonTitle, filled: true, action: action).frame(width: 124)
            }
        }
    }
}

// The moving sound bars from the iPhone island, in the style the theme picks.
struct WaveBars: View {
    var album: Color?
    var height: CGFloat
    var moves = true
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let peaks: [Double] = [0.55, 0.85, 1.0, 0.75, 0.5]

    var body: some View {
        if look.wave != .none {
            TimelineView(.animation(minimumInterval: 0.12, paused: reduceMotion || !moves)) { timeline in
                picture(at: timeline.date.timeIntervalSinceReferenceDate)
                    .animation(.linear(duration: 0.12), value: timeline.date)
            }
            .frame(height: height)
            .accessibilityHidden(true)
        }
    }

    private var color: Color { look.waveColor(album: album) }

    @ViewBuilder
    private func picture(at time: Double) -> some View {
        switch look.wave {
        case .bars:
            HStack(spacing: 2.5) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule().fill(color)
                        .frame(width: 2.8, height: max(height * level(index, at: time), 3))
                }
            }
        case .dots:
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { index in
                    Circle().fill(color)
                        .opacity(0.3 + 0.7 * Double(level(index, at: time)))
                        .frame(width: 4, height: 4)
                }
            }
        case .line:
            WaveLine(color: color, phase: time * 5, lift: moves ? 1 : 0.1)
                .frame(width: 26)
        case .none:
            EmptyView()
        }
    }

    private func level(_ index: Int, at time: Double) -> CGFloat {
        guard moves else { return 0.1 }
        let speed = 5.2 + Double(index) * 1.1
        let wave = abs(sin(time * speed + Double(index) * 1.7))
        return CGFloat(0.25 + 0.75 * wave * WaveBars.peaks[index])
    }
}

private struct WaveLine: View {
    var color: Color
    var phase: Double
    var lift: Double

    var body: some View {
        Canvas { context, size in
            let middle = Double(size.height) / 2
            let reach = middle * 0.8 * lift
            var path = Path()
            for x in stride(from: 0.0, through: Double(size.width), by: 1.5) {
                let edge = sin(x / Double(size.width) * Double.pi)
                let point = CGPoint(x: x, y: middle + sin(x * 0.55 + phase) * reach * edge)
                if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}

struct RoundButton: View {
    var icon: String
    var label: String
    var action: () -> Void
    @Environment(\.ink) private var ink
    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: look.buttonShape.radius(for: 34), style: .continuous)
                        .fill(ink.opacity(look.buttonFill))
                )
        }
        .buttonStyle(IslandButtonStyle(lifts: true))
        .accessibilityLabel(label)
    }
}

// A text field for the island. Return runs the action.
struct IslandField: View {
    var prompt: String
    @Binding var text: String
    var submit: () -> Void
    @Environment(\.ink) private var ink
    @Environment(\.look) private var look

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundColor(ink.opacity(0.65)))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .onSubmit(submit)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: look.buttonShape.radius(for: 34), style: .continuous)
                    .fill(ink.opacity(look.buttonFill))
            )
    }
}

struct Artwork: View {
    var image: NSImage?
    var size: CGFloat
    @Environment(\.ink) private var ink

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ink.opacity(0.16)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4))
                    .opacity(0.7)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
    }
}

struct CountdownText: View {
    var end: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(clockText(end?.timeIntervalSince(context.date) ?? 0))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

// Fills up as something completes.
struct FractionRing: View {
    var fraction: Double        // 0 to 1
    var size: CGFloat
    var line: CGFloat
    @Environment(\.accent) private var accent

    var body: some View {
        ZStack {
            Circle().stroke(accent.opacity(0.28), lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(min(max(fraction, 0), 1)))
                .stroke(accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.4), value: fraction)
    }
}

// Empties as time runs out.
struct ProgressRing: View {
    var from: Date
    var until: Date
    var size: CGFloat
    var line: CGFloat
    @Environment(\.accent) private var accent

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ring(fraction: left(at: context.date))
        }
        .frame(width: size, height: size)
    }

    private func left(at date: Date) -> CGFloat {
        let total = until.timeIntervalSince(from)
        guard total > 0 else { return 0 }
        return CGFloat(min(max(until.timeIntervalSince(date) / total, 0), 1))
    }

    private func ring(fraction: CGFloat) -> some View {
        ZStack {
            Circle().stroke(accent.opacity(0.28), lineWidth: line)
            Circle().trim(from: 0, to: fraction)
                .stroke(accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(line / 2)
    }
}

struct LevelBar: View {
    var level: Double       // 0 to 1
    @Environment(\.ink) private var ink

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.28))
                Capsule().fill(ink)
                    .frame(width: proxy.size.width * CGFloat(min(max(level, 0), 1)))
            }
        }
    }
}

func clockText(_ seconds: Double) -> String {
    let total = max(Int(seconds.rounded(.up)), 0)
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
    return String(format: "%d:%02d", minutes, secs)
}
