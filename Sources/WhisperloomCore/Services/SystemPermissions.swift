import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import Observation

@Observable
@MainActor
public final class SystemPermissions {
    public private(set) var microphoneGranted: Bool = false
    public private(set) var accessibilityGranted: Bool = false
    public private(set) var inputMonitoringGranted: Bool = false
    public private(set) var screenAudioGranted: Bool = false

    public var coreDictationReady: Bool {
        microphoneGranted && accessibilityGranted
    }

    public var allDictationPermissionsGranted: Bool {
        microphoneGranted && accessibilityGranted && inputMonitoringGranted
    }

    public init() {
        refresh()
    }

    public func refresh() {
        microphoneGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibilityGranted = AXIsProcessTrusted()
        inputMonitoringGranted = CGPreflightListenEventAccess()
        screenAudioGranted = CGPreflightScreenCaptureAccess()
    }

    public func requestMicrophone() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            microphoneGranted = true
            return true
        case .notDetermined:
            let ok = await AVCaptureDevice.requestAccess(for: .audio)
            microphoneGranted = ok
            return ok
        case .denied, .restricted:
            microphoneGranted = false
            openSystemPane("Privacy_Microphone")
            return false
        @unknown default:
            microphoneGranted = false
            return false
        }
    }

    public func promptAccessibility() {
        let opts: NSDictionary = ["AXTrustedCheckOptionPrompt": true]
        accessibilityGranted = AXIsProcessTrustedWithOptions(opts)
        if !accessibilityGranted {
            openSystemPane("Privacy_Accessibility")
        }
    }

    public func requestInputMonitoring() {
        inputMonitoringGranted = CGRequestListenEventAccess()
        if !inputMonitoringGranted {
            openSystemPane("Privacy_ListenEvent")
        }
    }

    public func requestSystemAudio() {
        screenAudioGranted = CGRequestScreenCaptureAccess()
        if !screenAudioGranted {
            openSystemPane("Privacy_ScreenCapture")
        }
    }

    public func openSystemPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
