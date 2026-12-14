import CoreAudio
import Foundation
import ServiceManagement

/// Temporarily mutes system output audio while holding the dictation shortcut so background music/videos
/// never bleed into the microphone, then restores the exact previous mute state on release.
@MainActor
public final class SystemAudioDucker {
    private var didMute = false
    private var previousMuteState: UInt32 = 0

    public init() {}

    public func engageMuteIfNeeded() {
        guard !didMute, let deviceID = defaultOutputDevice() else { return }
        guard let currentMute = getMuteState(deviceID: deviceID), currentMute == 0 else { return }
        previousMuteState = currentMute
        if setMuteState(deviceID: deviceID, muted: 1) {
            didMute = true
        }
    }

    public func restoreIfMuted() {
        guard didMute, let deviceID = defaultOutputDevice() else {
            didMute = false
            return
        }
        _ = setMuteState(deviceID: deviceID, muted: previousMuteState)
        didMute = false
    }

    private func defaultOutputDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private func getMuteState(deviceID: AudioDeviceID) -> UInt32? {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        return status == noErr ? muted : nil
    }

    private func setMuteState(deviceID: AudioDeviceID, muted: UInt32) -> Bool {
        var value = muted
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value) == noErr
    }
}

/// Native macOS `SMAppService` wrapper for Launch at Login.
@MainActor
public enum LaunchAtLoginManager {
    public static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    public static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}
