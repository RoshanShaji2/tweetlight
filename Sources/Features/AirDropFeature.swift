// Sends files with AirDrop. Drop them on the right half of the island, or choose them.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class AirDropFeature: Feature {
    init() {
        super.init(id: "airdrop", name: "AirDrop", icon: "dot.radiowaves.left.and.right",
                   summary: "Drop files on the right half of the island to send them with AirDrop", tint: .blue)
    }

    override func page() -> AnyView {
        AnyView(AirDropPage(feature: self))
    }

    func send(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else {
            showPeek(Peek(title: "AirDrop isn’t available", subtitle: "Turn on Wi-Fi and Bluetooth"))
            return
        }
        // The AirDrop window only comes to the front when the app is active.
        NSApplication.shared.activate(ignoringOtherApps: true)
        service.perform(withItems: files)
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Send"
        panel.message = "Choose what to send with AirDrop"
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let chosen = panel.urls
            Task { @MainActor in self?.send(chosen) }
        }
    }
}

struct AirDropPage: View {
    var feature: AirDropFeature
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().fill(accent.opacity(0.18))
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("AirDrop").font(.system(size: 17, weight: .semibold))
                Text("Drag files onto the right half of the island to send them.")
                    .font(.system(size: 12))
                    .opacity(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    feature.chooseFiles()
                } label: {
                    Label("Choose Files…", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(accent.opacity(0.22)))
                }
                .buttonStyle(IslandButtonStyle())
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }
}

// While files are dragged over the open island: the shelf on the left, AirDrop on the right.
struct DropChoice: View {
    var sendsWithAirDrop: Bool
    var hasShelf: Bool
    @Environment(\.accent) private var accent
    @Environment(\.ink) private var ink

    var body: some View {
        HStack(spacing: 10) {
            if hasShelf {
                zone("Keep on Shelf", icon: "tray.and.arrow.down.fill", isOn: !sendsWithAirDrop)
            }
            zone("Send with AirDrop", icon: "dot.radiowaves.left.and.right", isOn: sendsWithAirDrop)
        }
        .allowsHitTesting(false)
    }

    private func zone(_ title: String, icon: String, isOn: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 26, weight: .semibold))
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(isOn ? accent : ink.opacity(0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.black.opacity(isOn ? 0.82 : 0.66)))
        .overlay(shape.strokeBorder(isOn ? accent : ink.opacity(0.25),
                                    style: StrokeStyle(lineWidth: isOn ? 2.5 : 1, dash: isOn ? [] : [6, 4])))
        .scaleEffect(isOn ? 1 : 0.97)
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}
