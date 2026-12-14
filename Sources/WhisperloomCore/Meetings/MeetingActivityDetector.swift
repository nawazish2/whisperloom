import AppKit
import CoreAudio
import Foundation

public struct DetectedCall: Equatable, Sendable {
    public let bundleID: String
    public let platformName: String
    public let suggestedTitle: String

    public init(bundleID: String, platformName: String, suggestedTitle: String) {
        self.bundleID = bundleID
        self.platformName = platformName
        self.suggestedTitle = suggestedTitle
    }
}

/// Event-driven zero-idle-CPU meeting call detector.
/// Watches macOS frontmost-app activation and CoreAudio process input activity to detect
/// Zoom, FaceTime, Microsoft Teams, Webex, Slack Huddles, Discord, and Google Meet / Zoom browser calls.
@MainActor
public final class MeetingActivityDetector {
    public var onCallDetected: ((DetectedCall) -> Void)?
    public var isEnabled: Bool = true {
        didSet {
            if isEnabled { startObserving() } else { stopObserving() }
        }
    }

    private var workspaceObserver: NSObjectProtocol?
    private var dismissedBundleIDs: Set<String> = []
    private var lastDetected: DetectedCall?

    private static let nativeCallApps: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.apple.FaceTime": "FaceTime",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.cisco.webexmeetingsapp": "Webex",
        "com.tinyspeck.slackmacgap": "Slack Huddle",
        "com.hnc.Discord": "Discord"
    ]

    private static let browserBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.brave.Browser",
        "org.mozilla.firefox",
        "com.microsoft.edgemac"
    ]

    public init() {}

    public func startObserving() {
        guard isEnabled, workspaceObserver == nil else { return }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkActiveCall()
            }
        }
    }

    public func stopObserving() {
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceObserver = nil
        }
        lastDetected = nil
    }

    public func markDismissed(bundleID: String) {
        dismissedBundleIDs.insert(bundleID)
        if lastDetected?.bundleID == bundleID {
            lastDetected = nil
        }
    }

    public func checkActiveCall() {
        guard isEnabled,
              let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else {
            return
        }

        // Only offer when a microphone is actually active in the system so opening Zoom settings doesn't trigger false alerts
        guard Self.isAnyMicrophoneRunning() else {
            // Reset dismissed set once the call finishes
            dismissedBundleIDs.removeAll()
            return
        }

        guard !dismissedBundleIDs.contains(bundleID) else { return }

        if let platform = Self.nativeCallApps[bundleID] {
            let call = DetectedCall(bundleID: bundleID, platformName: platform, suggestedTitle: "\(platform) Meeting")
            if lastDetected != call {
                lastDetected = call
                onCallDetected?(call)
            }
            return
        }

        if Self.browserBundleIDs.contains(bundleID),
           let webPlatform = Self.detectBrowserMeetingPlatform(forPID: front.processIdentifier) {
            let call = DetectedCall(bundleID: bundleID, platformName: webPlatform, suggestedTitle: "\(webPlatform) Call")
            if lastDetected != call {
                lastDetected = call
                onCallDetected?(call)
            }
        }
    }

    /// Checks CoreAudio hardware input devices for active capture without waking up AVAudioEngine.
    public nonisolated static func isAnyMicrophoneRunning() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else {
            return false
        }
        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(deviceID, &runAddr, 0, nil, &runSize, &running) == noErr {
            return running != 0
        }
        return false
    }

    private static func detectBrowserMeetingPlatform(forPID pid: pid_t) -> String? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let title = info[kCGWindowName as String] as? String,
                  !title.isEmpty else { continue }
            let lower = title.lowercased()
            if lower.contains("meet - ") || lower.contains("google meet") { return "Google Meet" }
            if lower.contains("zoom meeting") || lower.contains("zoom workplace") { return "Zoom" }
            if lower.contains("microsoft teams") { return "Microsoft Teams" }
            if lower.contains("huddle") { return "Slack Huddle" }
            if lower.contains("whereby") { return "Whereby" }
        }
        return nil
    }
}
