import AVFAudio
import CoreAudio
import Foundation

/// A physical or Bluetooth audio input device keyed by its stable CoreAudio UID.
public struct AudioInputDevice: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Zero-polling CoreAudio hardware listener for microphone hot-plug, AirPods connect/disconnect,
/// and system default input changes (`0.0%` idle CPU).
public final class AudioDeviceChangeObserver: @unchecked Sendable {
    private let systemObject = AudioObjectID(kAudioObjectSystemObject)
    private var devicesAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var defaultInputAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var listenerBlock: AudioObjectPropertyListenerBlock?

    public init(onChange: @escaping @Sendable () -> Void) {
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            onChange()
        }
        self.listenerBlock = block
        AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddr, DispatchQueue.main, block)
        AudioObjectAddPropertyListenerBlock(systemObject, &defaultInputAddr, DispatchQueue.main, block)
    }

    deinit {
        if let block = listenerBlock {
            AudioObjectRemovePropertyListenerBlock(systemObject, &devicesAddr, DispatchQueue.main, block)
            AudioObjectRemovePropertyListenerBlock(systemObject, &defaultInputAddr, DispatchQueue.main, block)
        }
    }
}

/// Zero-overhead CoreAudio microphone enumeration and device binding.
/// Filters out private aggregate loopback taps and resolves saved UIDs cleanly across unplug/replug.
public enum AudioInputDeviceManager {
    private static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    public static func availableInputs() -> [AudioInputDevice] {
        enumerateInputs().map(\.device)
    }

    public static func systemDefaultInput() -> AudioInputDevice? {
        var addr = propertyAddress(kAudioHardwarePropertyDefaultInputDevice)
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(systemObject, &addr, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else {
            return nil
        }
        return makeDevice(from: deviceID)
    }

    /// Resolves an explicit CoreAudio device UID only if that device is currently connected;
    /// returns nil when unplugged so callers fall back cleanly to the active system default input.
    public static func resolveExplicitDeviceID(forUID uid: String?) -> AudioDeviceID? {
        guard let uid, !uid.isEmpty else { return nil }
        return enumerateInputs().first(where: { $0.device.id == uid })?.id
    }

    public static func resolveDeviceID(forUID uid: String?) -> AudioDeviceID? {
        let all = enumerateInputs()
        if let uid, !uid.isEmpty, let match = all.first(where: { $0.device.id == uid }) {
            return match.id
        }
        if let def = systemDefaultInput(), let match = all.first(where: { $0.device.id == def.id }) {
            return match.id
        }
        return all.first?.id
    }

    public static func resolvedDisplayName(forUID uid: String?) -> String {
        if let uid, !uid.isEmpty, let found = availableInputs().first(where: { $0.id == uid }) {
            return found.name
        }
        if let def = systemDefaultInput() {
            return "\(def.name) (Automatic)"
        }
        return "System Default"
    }

    /// Binds a specific CoreAudio input device onto an `AVAudioEngine`'s input audio unit before `prepare()`.
    /// If the saved device was unplugged, returns `false` without mutating the audio unit so macOS uses the current default mic.
    @discardableResult
    public static func bindInputDevice(uid: String?, to engine: AVAudioEngine) -> Bool {
        guard let targetID = resolveExplicitDeviceID(forUID: uid),
              let audioUnit = engine.inputNode.audioUnit else {
            return false
        }
        var mutableID = targetID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &mutableID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        return status == noErr
    }

    private struct RawInput {
        let id: AudioDeviceID
        let device: AudioInputDevice
    }

    private static func enumerateInputs() -> [RawInput] {
        var addr = propertyAddress(kAudioHardwarePropertyDevices)
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObject, &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(systemObject, &addr, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }
        return ids.compactMap { id in
            makeDevice(from: id).map { RawInput(id: id, device: $0) }
        }
    }

    private static func makeDevice(from id: AudioDeviceID) -> AudioInputDevice? {
        var streamsAddr = propertyAddress(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &streamsAddr, 0, nil, &size) == noErr,
              size > 0,
              !isPrivateAggregate(id),
              let uid = readCFString(kAudioDevicePropertyDeviceUID, on: id),
              let name = readCFString(kAudioObjectPropertyName, on: id) else {
            return nil
        }
        return AudioInputDevice(id: uid, name: name)
    }

    private static func isPrivateAggregate(_ id: AudioDeviceID) -> Bool {
        var addr = propertyAddress(kAudioAggregateDevicePropertyComposition)
        var value: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr,
              let dict = value?.takeRetainedValue() as? [String: Any] else {
            return false
        }
        return dict[kAudioAggregateDeviceIsPrivateKey] as? Bool ?? false
    }

    private static func readCFString(_ selector: AudioObjectPropertySelector, on id: AudioDeviceID) -> String? {
        var addr = propertyAddress(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value?.takeRetainedValue() as String?
    }

    private static func propertyAddress(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
