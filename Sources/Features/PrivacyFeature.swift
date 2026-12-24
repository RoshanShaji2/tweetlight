// A green light beside the notch while an app uses the camera, orange for the microphone.

import AppKit
import AVFoundation
import CoreAudio
import SwiftUI

// Which apps are recording sound right now, by bundle ID.
enum Microphones {
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func recordingApps() -> [String] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes) == noErr else { return [] }
        let mine = Bundle.main.bundleIdentifier
        return processes.compactMap { process -> String? in
            var running = address(kAudioProcessPropertyIsRunningInput)
            var value = UInt32(0)
            var valueSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(process, &running, 0, nil, &valueSize, &value) == noErr,
                  value != 0 else { return nil }
            var bundle = address(kAudioProcessPropertyBundleID)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let id = AudioObjectGetPropertyData(process, &bundle, 0, nil, &nameSize, &name) == noErr
                ? (name?.takeRetainedValue() as String? ?? "") : ""
            return id == mine ? nil : id
        }
    }

    // A readable name for a bundle ID, also for helper processes like a browser's.
    static func appName(_ bundleID: String) -> String? {
        var id = bundleID
        while !id.isEmpty {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first,
               let name = app.localizedName {
                return name
            }
            guard let dot = id.lastIndex(of: ".") else { break }
            id = String(id[..<dot])
        }
        return nil
    }
}

final class PrivacyFeature: Feature {
    @Published private(set) var recorders: [Recorder] = []   // for Options
    // Apps whose microphone use is never shown, by bundle ID or its start.
    // Claude is in by default: its voice features keep the microphone open.
    @Published private(set) var ignored: [String] {
        didSet {
            UserDefaults.standard.set(ignored, forKey: "privacyIgnored")
            startOver()
        }
    }

    struct Recorder: Equatable, Identifiable {
        var bundleID: String
        var name: String
        var id: String { bundleID }
    }
    @Published private(set) var cameraOn = false
    @Published var showsMic: Bool {
        didSet {
            UserDefaults.standard.set(showsMic, forKey: "privacyMic")
            startOver()
        }
    }
    @Published var showsCamera: Bool {
        didSet {
            UserDefaults.standard.set(showsCamera, forKey: "privacyCamera")
            startOver()
        }
    }

    private var ticker: Timer?
    private var cameras: [AVCaptureDevice] = []
    private var lookedUp = Date.distantPast
    private var micOn = false

    init() {
        showsMic = UserDefaults.standard.object(forKey: "privacyMic") as? Bool ?? true
        ignored = UserDefaults.standard.stringArray(forKey: "privacyIgnored") ?? ["com.anthropic."]
        showsCamera = UserDefaults.standard.object(forKey: "privacyCamera") as? Bool ?? true
        super.init(id: "privacy", name: "Camera and Mic Light", icon: "video.fill",
                   summary: "A green light while an app uses the camera, orange for the microphone",
                   tint: .green)
    }

    override var hasPage: Bool { false }
    override var hasOptions: Bool { true }

    override func options() -> AnyView {
        AnyView(PrivacyOptions(feature: self))
    }

    override func start() {
        check()
        ticker = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    override func stop() {
        ticker?.invalidate()
        ticker = nil
        cameraOn = false
        micOn = false
    }

    func isIgnored(_ bundleID: String) -> Bool {
        ignored.contains { bundleID == $0 || ($0.hasSuffix(".") && bundleID.hasPrefix($0)) }
    }

    func ignore(_ recorder: Recorder) {
        guard !isIgnored(recorder.bundleID) else { return }
        ignored.append(recorder.bundleID)
    }

    func stopIgnoring(_ entry: String) {
        ignored.removeAll { $0 == entry }
    }

    func label(for entry: String) -> String {
        if entry == "com.anthropic." { return "Claude" }
        return Microphones.appName(entry) ?? entry
    }

    private func startOver() {
        compact = nil
        cameraOn = false
        micOn = false
        check()
    }

    private func check() {
        guard isRunning else { return }
        // Cameras come and go rarely, so the list is only refreshed now and then.
        if Date().timeIntervalSince(lookedUp) > 20 {
            cameras = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                mediaType: .video, position: .unspecified).devices
            lookedUp = Date()
        }
        let camera = showsCamera && cameras.contains { $0.isInUseByAnotherApplication }
        var seen = Set<String>()
        let found = Microphones.recordingApps()
            .filter { seen.insert($0).inserted }
            .map { Recorder(bundleID: $0, name: Microphones.appName($0) ?? $0) }
        if found != recorders { recorders = found }
        let counted = found.filter { !isIgnored($0.bundleID) }
        var named = Set<String>()
        let names = counted.map { $0.name }.filter { named.insert($0).inserted }
        let mic = showsMic && !counted.isEmpty
        guard camera != cameraOn || mic != micOn else { return }
        let started = (camera && !cameraOn) || (mic && !micOn)
        cameraOn = camera
        micOn = mic
        guard camera || mic else {
            compact = nil
            return
        }
        let text = camera && mic ? "Cam + mic" : camera ? "Camera" : "Mic"
        // A light, not news: it gives way to music and timers and sits in the small bubble.
        compact = CompactItem(icon: camera ? "video.fill" : "mic.fill", text: text,
                              color: camera ? .green : .orange, priority: 5)
        if started {
            showPeek(Peek(title: camera ? "Camera is on" : "Microphone is on",
                          subtitle: mic ? names.joined(separator: ", ") : ""))
        }
    }
}

struct PrivacyOptions: View {
    @ObservedObject var feature: PrivacyFeature

    var body: some View {
        Toggle("Light for the camera", isOn: $feature.showsCamera)
        Toggle("Light for the microphone", isOn: $feature.showsMic)
        if feature.recorders.isEmpty {
            LabeledContent("Using the microphone now", value: "Nothing")
        } else {
            ForEach(feature.recorders) { recorder in
                LabeledContent(recorder.name) {
                    if feature.isIgnored(recorder.bundleID) {
                        Text("Ignored").foregroundStyle(.secondary)
                    } else {
                        Button("Ignore") { feature.ignore(recorder) }
                    }
                }
            }
        }
        ForEach(feature.ignored, id: \.self) { entry in
            LabeledContent("Never shown: \(feature.label(for: entry))") {
                Button("Show Again") { feature.stopIgnoring(entry) }
            }
        }
        Text("Apps that keep the microphone open without recording can be ignored here.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}
