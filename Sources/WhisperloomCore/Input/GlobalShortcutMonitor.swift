import AppKit
import ApplicationServices
import Carbon
import Foundation
import IOKit.hidsystem

/// Bulletproof global hotkey engine:
/// - For `⌥ Space`, uses Carbon `RegisterEventHotKey` so it works immediately with ZERO Accessibility or Input Monitoring permissions.
/// - For single-modifier triggers (`Fn`, `Right ⌥`, `Right ⌘`, `Right ⌃`), uses hardware device-mask `NSEvent` monitors with 0 ms press latency.
/// - Supports hold-to-talk, double-tap hands-free lock, and `Esc` cancel while recording.
@MainActor
public final class GlobalShortcutMonitor {
    public enum TriggerEvent: Sendable {
        case holdBegan
        case holdEnded
        case lockToggledOn
        case lockToggledOff
        case cancelled
    }

    public var shortcut: TriggerShortcut = .optionSpace
    public var doubleTapLockEnabled: Bool = true
    public var onEvent: ((TriggerEvent) -> Void)?

    private let hotKeyID = EventHotKeyID(signature: 0x574C4F4D, id: 1) // 'WLOM'
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?

    private var localFlagsMonitor: Any?
    private var globalFlagsMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?

    private var isKeyDown = false
    private var isHoldActive = false
    private var isLockedActive = false
    private var pressStartTime: TimeInterval = 0
    private var lastTapUpTime: TimeInterval = 0
    private var chordInterrupted = false

    private let doubleTapWindow: TimeInterval = 0.32
    private let tapMaxDuration: TimeInterval = 0.22

    public init() {}

    isolated deinit {
        stop()
        if let hotKeyHandler {
            RemoveEventHandler(hotKeyHandler)
        }
    }

    public var isActive: Bool {
        hotKeyRef != nil || localFlagsMonitor != nil
    }

    @discardableResult
    public func start() -> Bool {
        stop()

        installEscapeMonitors()

        switch shortcut {
        case .optionSpace:
            return registerCarbonOptionSpace()
        case .rightOption, .fnGlobe, .rightCommand, .rightControl:
            return installModifierMonitors()
        }
    }

    public func stop() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m); globalFlagsMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        resetInternalState()
    }

    public func resetInternalState() {
        isKeyDown = false
        isHoldActive = false
        isLockedActive = false
        chordInterrupted = false
    }

    // MARK: - Carbon HotKey (`⌥ Space` works without Accessibility or Input Monitoring)

    private func registerCarbonOptionSpace() -> Bool {
        if hotKeyHandler == nil {
            var specs = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
            ]
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, userData in
                    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                    return MainActor.assumeIsolated {
                        Unmanaged<GlobalShortcutMonitor>.fromOpaque(userData).takeUnretainedValue().handleCarbonEvent(event)
                    }
                },
                specs.count,
                &specs,
                refcon,
                &hotKeyHandler
            )
            guard status == noErr else { return false }
        }

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return false }
        self.hotKeyRef = ref
        return true
    }

    private func handleCarbonEvent(_ event: EventRef) -> OSStatus {
        var received = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &received
        )
        guard status == noErr,
              received.signature == hotKeyID.signature,
              received.id == hotKeyID.id else {
            return OSStatus(eventNotHandledErr)
        }

        if GetEventKind(event) == UInt32(kEventHotKeyPressed) {
            handleTriggerPressed()
        } else {
            handleTriggerReleased()
        }
        return noErr
    }

    // MARK: - Single-Modifier Monitors (`Fn`, `Right ⌥`, `Right ⌘`, `Right ⌃`) with 0 ms press latency

    private func installModifierMonitors() -> Bool {
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.handleModifierEvent(event) }
            return event
        }
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.handleModifierEvent(event) }
        }
        return localFlagsMonitor != nil
    }

    private func handleModifierEvent(_ event: NSEvent) {
        let targetKey = expectedKeyCode(for: shortcut)
        guard Int(event.keyCode) == targetKey,
              let mask = Self.deviceModifierMasks[targetKey] else { return }

        let pressed = (event.modifierFlags.rawValue & UInt(mask)) != 0
        guard pressed != isKeyDown else { return }

        if pressed {
            // Only trigger if this modifier is pressed cleanly without another conflicting modifier
            let activeMods = event.modifierFlags.intersection([.control, .option, .shift, .command, .function])
            let expectedMod = expectedModifierFlag(for: shortcut)
            guard activeMods == expectedMod else { return }
            chordInterrupted = false
            handleTriggerPressed()
        } else {
            handleTriggerReleased()
        }
    }

    // MARK: - Escape & Chord Interruption Monitors

    private func installEscapeMonitors() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let swallowed = MainActor.assumeIsolated { self?.handleKeyDown(event) ?? false }
            return swallowed ? nil : event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { _ = self?.handleKeyDown(event) }
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if Int(event.keyCode) == kVK_Escape, (isHoldActive || isLockedActive) {
            resetInternalState()
            onEvent?(.cancelled)
            return true
        }
        // If user holds a modifier and presses another letter (e.g. Right ⌘ + C), treat as shortcut chord, not dictation
        if shortcut != .optionSpace, isKeyDown, Int(event.keyCode) != expectedKeyCode(for: shortcut) {
            chordInterrupted = true
            if isHoldActive {
                isHoldActive = false
                onEvent?(.cancelled)
            }
        }
        return false
    }

    // MARK: - Unified Press/Release State Machine (0 ms start latency!)

    private func handleTriggerPressed() {
        let now = ProcessInfo.processInfo.systemUptime
        isKeyDown = true
        pressStartTime = now

        if isLockedActive {
            isLockedActive = false
            lastTapUpTime = 0
            onEvent?(.lockToggledOff)
            return
        }

        if doubleTapLockEnabled, (now - lastTapUpTime) <= doubleTapWindow {
            lastTapUpTime = 0
            isLockedActive = true
            isHoldActive = false
            onEvent?(.lockToggledOn)
            return
        }

        // Start listening IMMEDIATELY at 0 ms so zero opening syllables are clipped
        isHoldActive = true
        onEvent?(.holdBegan)
    }

    private func handleTriggerReleased() {
        let now = ProcessInfo.processInfo.systemUptime
        isKeyDown = false
        let held = now - pressStartTime

        if isLockedActive {
            return
        }

        if isHoldActive {
            isHoldActive = false
            if chordInterrupted {
                lastTapUpTime = 0
                return
            }
            if doubleTapLockEnabled && held < tapMaxDuration {
                // Quick tap: arm double-tap lock window and abort the accidental micro-tap quietly
                lastTapUpTime = now
                onEvent?(.cancelled)
            } else {
                lastTapUpTime = 0
                onEvent?(.holdEnded)
            }
        }
    }

    private func expectedKeyCode(for shortcut: TriggerShortcut) -> Int {
        switch shortcut {
        case .rightOption: kVK_RightOption
        case .fnGlobe: kVK_Function
        case .rightCommand: kVK_RightCommand
        case .rightControl: kVK_RightControl
        case .optionSpace: kVK_Space
        }
    }

    private func expectedModifierFlag(for shortcut: TriggerShortcut) -> NSEvent.ModifierFlags {
        switch shortcut {
        case .rightOption, .optionSpace: .option
        case .fnGlobe: .function
        case .rightCommand: .command
        case .rightControl: .control
        }
    }

    private static let deviceModifierMasks: [Int: Int32] = [
        kVK_Control: NX_DEVICELCTLKEYMASK,
        kVK_RightControl: NX_DEVICERCTLKEYMASK,
        kVK_Option: NX_DEVICELALTKEYMASK,
        kVK_RightOption: NX_DEVICERALTKEYMASK,
        kVK_Command: NX_DEVICELCMDKEYMASK,
        kVK_RightCommand: NX_DEVICERCMDKEYMASK,
        kVK_Function: NX_SECONDARYFNMASK
    ]
}
