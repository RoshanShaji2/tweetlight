// Reads and changes the Mac's sound output: device, volume and mute.

import AudioToolbox
import CoreAudio
import Foundation

struct AudioOutput: Equatable, Identifiable {
    var id: AudioObjectID
    var name: String

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let mainVolume = AudioObjectPropertySelector(0x766D_7663)     // 'vmvc'

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func current() -> AudioObjectID? {
        var target = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var found = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(system, &target, 0, nil, &size, &found)
        return status == noErr && found != 0 ? found : nil
    }

    static func currentName() -> String? {
        guard let device = current() else { return nil }
        return name(of: device)
    }

    // Runs when the sound moves to other speakers or headphones.
    static func watchCurrent(_ changed: @escaping @Sendable () -> Void) {
        var target = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        _ = AudioObjectAddPropertyListenerBlock(system, &target, DispatchQueue.main) { _, _ in changed() }
    }

    static func use(_ device: AudioObjectID) {
        var target = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var chosen = device
        _ = AudioObjectSetPropertyData(system, &target, 0, nil,
                                       UInt32(MemoryLayout<AudioObjectID>.size), &chosen)
    }

    static func all() -> [AudioOutput] {
        var target = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &target, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &target, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.compactMap { device in
            guard hasOutput(device), let title = name(of: device) else { return nil }
            return AudioOutput(id: device, name: title)
        }
    }

    private static func hasOutput(_ device: AudioObjectID) -> Bool {
        var target = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
        var size = UInt32(0)
        return AudioObjectGetPropertyDataSize(device, &target, 0, nil, &size) == noErr && size > 0
    }

    private static func name(of device: AudioObjectID) -> String? {
        var target = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var found: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &target, 0, nil, &size, &found) == noErr else { return nil }
        return found?.takeRetainedValue() as String?
    }

    // nil when the device has no volume of its own, like many HDMI screens.
    static func volume(of device: AudioObjectID) -> Double? {
        var target = address(mainVolume, kAudioDevicePropertyScopeOutput)
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &target),
              AudioObjectGetPropertyData(device, &target, 0, nil, &size, &value) == noErr else { return nil }
        return Double(value)
    }

    static func setVolume(_ level: Double, of device: AudioObjectID) {
        var target = address(mainVolume, kAudioDevicePropertyScopeOutput)
        var value = Float32(min(max(level, 0), 1))
        guard AudioObjectHasProperty(device, &target) else { return }
        _ = AudioObjectSetPropertyData(device, &target, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }

    static func isMuted(_ device: AudioObjectID) -> Bool {
        var target = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &target),
              AudioObjectGetPropertyData(device, &target, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    static func setMuted(_ muted: Bool, of device: AudioObjectID) {
        var target = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value: UInt32 = muted ? 1 : 0
        guard AudioObjectHasProperty(device, &target) else { return }
        _ = AudioObjectSetPropertyData(device, &target, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}
