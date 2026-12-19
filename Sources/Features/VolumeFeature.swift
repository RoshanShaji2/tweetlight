// Shows the volume beside the notch for a moment when it changes.

import AudioToolbox
import CoreAudio
import SwiftUI

final class VolumeFeature: Feature {
    // The main volume of an output device ('vmvc').
    private static let mainVolume = AudioObjectPropertySelector(0x766D_7663)

    private var device = AudioObjectID(0)
    private var watched: Set<AudioObjectID> = []
    private var watchingDefault = false
    private var lastLevel: Double?
    private var lastMuted = false
    private var alertNumber = 0

    init() {
        super.init(id: "volume", name: "Volume and Headphones", icon: "speaker.wave.2.fill",
                   summary: "A level bar when the volume changes, and a note when you switch output", tint: .purple)
    }

    override var hasPage: Bool { false }

    override func start() {
        useDefaultDevice(announce: false)
        guard !watchingDefault else { return }
        watchingDefault = true
        var address = property(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        _ = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address,
                                                DispatchQueue.main) { [weak self] _, _ in
            Task { @MainActor in self?.useDefaultDevice(announce: true) }
        }
    }

    private func property(_ selector: AudioObjectPropertySelector,
                          _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    // Follows the speakers or headphones in use.
    private func useDefaultDevice(announce: Bool) {
        var address = property(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var found = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                         0, nil, &size, &found) == noErr, found != 0 else { return }
        if announce && isRunning && found != device, let name = readName(of: found) {
            showPeek(Peek(title: name, subtitle: "Sound output"))
        }
        device = found
        lastLevel = readLevel()
        lastMuted = readMuted()
        guard !watched.contains(found) else { return }
        watched.insert(found)
        for selector in [VolumeFeature.mainVolume, kAudioDevicePropertyMute] {
            var target = property(selector, kAudioDevicePropertyScopeOutput)
            guard AudioObjectHasProperty(found, &target) else { continue }
            _ = AudioObjectAddPropertyListenerBlock(found, &target, DispatchQueue.main) { [weak self] _, _ in
                Task { @MainActor in self?.changed() }
            }
        }
    }

    private func readName(of target: AudioObjectID) -> String? {
        var address = property(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(target, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private func readLevel() -> Double? {
        var address = property(VolumeFeature.mainVolume, kAudioDevicePropertyScopeOutput)
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return Double(value)
    }

    private func readMuted() -> Bool {
        var address = property(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    private func changed() {
        guard isRunning, let level = readLevel() else { return }
        let muted = readMuted()
        guard level != lastLevel || muted != lastMuted else { return }
        lastLevel = level
        lastMuted = muted
        let silent = muted || level == 0
        alertNumber += 1
        let mine = alertNumber
        compact = CompactItem(icon: silent ? "speaker.slash.fill" : "speaker.wave.2.fill",
                              level: silent ? 0 : level, priority: 70, bubble: false)
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if mine == alertNumber { compact = nil }
        }
    }
}
