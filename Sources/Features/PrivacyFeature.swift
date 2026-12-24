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
    private var ticker: Timer?
    private var cameras: [AVCaptureDevice] = []
    private var lookedUp = Date.distantPast
    private var cameraOn = false
    private var micOn = false

    init() {
        super.init(id: "privacy", name: "Camera and Mic Light", icon: "video.fill",
                   summary: "A green light while an app uses the camera, orange for the microphone",
                   tint: .green)
    }

    override var hasPage: Bool { false }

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

    private func check() {
        // Cameras come and go rarely, so the list is only refreshed now and then.
        if Date().timeIntervalSince(lookedUp) > 20 {
            cameras = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                mediaType: .video, position: .unspecified).devices
            lookedUp = Date()
        }
        let camera = cameras.contains { $0.isInUseByAnotherApplication }
        let recorders = Microphones.recordingApps()
        let mic = !recorders.isEmpty
        guard camera != cameraOn || mic != micOn else { return }
        let started = (camera && !cameraOn) || (mic && !micOn)
        cameraOn = camera
        micOn = mic
        guard camera || mic else {
            compact = nil
            return
        }
        let text = camera && mic ? "Cam + mic" : camera ? "Camera" : "Mic"
        compact = CompactItem(icon: camera ? "video.fill" : "mic.fill", text: text,
                              color: camera ? .green : .orange, priority: 40)
        if started {
            let names = recorders.compactMap(Microphones.appName)
            var seen = Set<String>()
            let who = names.filter { seen.insert($0).inserted }
            showPeek(Peek(title: camera ? "Camera is on" : "Microphone is on",
                          subtitle: mic ? who.joined(separator: ", ") : ""))
        }
    }
}
