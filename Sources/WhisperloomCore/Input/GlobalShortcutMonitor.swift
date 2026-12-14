import ApplicationServices
import Carbon
import Foundation

/// Global hotkey engine supporting both `⌥ Space` (consuming the Space keystroke cleanly so no stray space is typed)
/// and single-modifier triggers (`Right ⌥`, `Fn`, `Right ⌘`, `Right ⌃`) with hold-to-talk, double-tap lock, and `Esc` cancel.
@MainActor
public final class GlobalShortcutMonitor {
    public enum TriggerEvent: Sendable {
        case holdBegan
        case holdEnded
        case lockToggledOn
        case lockToggledOff
        case cancelled
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    public var shortcut: TriggerShortcut = .optionSpace
    public var doubleTapLockEnabled: Bool = true
    public var onEvent: ((TriggerEvent) -> Void)?

    private var isModifierDown = false
    private var isOptionSpaceComboActive = false
    private var pressStartTime: TimeInterval = 0
    private var lastTapUpTime: TimeInterval = 0
    private var chordInterrupted = false
    private var isHoldActive = false
    private var isLockedActive = false
    private var holdTimerTask: Task<Void, Never>?

    private let holdThreshold: TimeInterval = 0.20
    private let doubleTapWindow: TimeInterval = 0.34

    public init() {}

    public var isActive: Bool { eventTap != nil }

    @discardableResult
    public func start() -> Bool {
        stop()

        let mask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<GlobalShortcutMonitor>.fromOpaque(userInfo).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = monitor.eventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                let shouldSwallow = MainActor.assumeIsolated {
                    monitor.processCGEvent(type: type, event: event)
                }
                return shouldSwallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    public func stop() {
        holdTimerTask?.cancel()
        holdTimerTask = nil
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        resetInternalState()
    }

    public func resetInternalState() {
        holdTimerTask?.cancel()
        holdTimerTask = nil
        isModifierDown = false
        isOptionSpaceComboActive = false
        chordInterrupted = false
        isHoldActive = false
        isLockedActive = false
    }

    /// Returns `true` if the event should be swallowed (e.g. `⌥ Space` or `Esc` while dictating).
    private func processCGEvent(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        // Universal Escape to cancel while recording
        if type == .keyDown, keyCode == Int64(kVK_Escape), (isHoldActive || isLockedActive) {
            resetInternalState()
            onEvent?(.cancelled)
            return true
        }

        switch shortcut {
        case .optionSpace:
            return handleOptionSpace(type: type, keyCode: keyCode, flags: flags, isAutoRepeat: isAutoRepeat)
        case .rightOption, .fnGlobe, .rightCommand, .rightControl:
            return handleSingleModifier(type: type, keyCode: keyCode, flags: flags)
        }
    }

    private func handleOptionSpace(
        type: CGEventType,
        keyCode: Int64,
        flags: CGEventFlags,
        isAutoRepeat: Bool
    ) -> Bool {
        let optionHeld = flags.contains(.maskAlternate)
            && !flags.contains(.maskCommand)
            && !flags.contains(.maskControl)

        if type == .keyDown, keyCode == Int64(kVK_Space), optionHeld {
            if isAutoRepeat { return true }
            let now = ProcessInfo.processInfo.systemUptime

            if isLockedActive {
                isLockedActive = false
                isOptionSpaceComboActive = false
                lastTapUpTime = 0
                onEvent?(.lockToggledOff)
                return true
            }

            isOptionSpaceComboActive = true
            pressStartTime = now

            if doubleTapLockEnabled, (now - lastTapUpTime) <= doubleTapWindow {
                lastTapUpTime = 0
                isLockedActive = true
                isHoldActive = false
                onEvent?(.lockToggledOn)
                return true
            }

            isHoldActive = true
            onEvent?(.holdBegan)
            return true
        }

        if type == .keyUp, keyCode == Int64(kVK_Space), isOptionSpaceComboActive {
            let now = ProcessInfo.processInfo.systemUptime
            isOptionSpaceComboActive = false
            let heldDuration = now - pressStartTime

            if isLockedActive {
                return true
            }

            if isHoldActive {
                isHoldActive = false
                if doubleTapLockEnabled && heldDuration < 0.18 {
                    // Quick tap: cancel hold and arm double-tap window
                    lastTapUpTime = now
                    onEvent?(.cancelled)
                } else {
                    lastTapUpTime = 0
                    onEvent?(.holdEnded)
                }
                return true
            }
        }

        // If Option itself is released while Space was held, finish cleanly
        if type == .flagsChanged, !flags.contains(.maskAlternate), isOptionSpaceComboActive, isHoldActive {
            isOptionSpaceComboActive = false
            isHoldActive = false
            onEvent?(.holdEnded)
        }

        return false
    }

    private func handleSingleModifier(
        type: CGEventType,
        keyCode: Int64,
        flags: CGEventFlags
    ) -> Bool {
        let targetKeyCode = expectedKeyCode(for: shortcut)

        if type == .keyDown {
            if isModifierDown && keyCode != targetKeyCode {
                chordInterrupted = true
                holdTimerTask?.cancel()
                holdTimerTask = nil
                if isHoldActive {
                    isHoldActive = false
                    onEvent?(.cancelled)
                }
            }
            return false
        }

        guard type == .flagsChanged, keyCode == targetKeyCode else { return false }

        let now = ProcessInfo.processInfo.systemUptime
        let pressed = isFlagActive(flags: flags, for: shortcut)

        if pressed && !isModifierDown {
            isModifierDown = true
            pressStartTime = now
            chordInterrupted = false

            if isLockedActive {
                isLockedActive = false
                lastTapUpTime = 0
                onEvent?(.lockToggledOff)
                return false
            }

            let delayMs = Int(holdThreshold * 1000)
            holdTimerTask?.cancel()
            holdTimerTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard let self, !Task.isCancelled, self.isModifierDown, !self.chordInterrupted, !self.isLockedActive else {
                    return
                }
                self.isHoldActive = true
                self.onEvent?(.holdBegan)
            }
        } else if !pressed && isModifierDown {
            isModifierDown = false
            holdTimerTask?.cancel()
            holdTimerTask = nil
            let held = now - pressStartTime

            if isHoldActive {
                isHoldActive = false
                lastTapUpTime = 0
                onEvent?(.holdEnded)
                return false
            }

            if !chordInterrupted, held < holdThreshold, doubleTapLockEnabled {
                if (now - lastTapUpTime) <= doubleTapWindow {
                    lastTapUpTime = 0
                    isLockedActive = true
                    onEvent?(.lockToggledOn)
                } else {
                    lastTapUpTime = now
                }
            } else {
                lastTapUpTime = 0
            }
        }

        return false
    }

    private func expectedKeyCode(for shortcut: TriggerShortcut) -> Int64 {
        switch shortcut {
        case .rightOption: 0x3D
        case .fnGlobe: 0x3F
        case .rightCommand: 0x36
        case .rightControl: 0x3E
        case .optionSpace: 0x31
        }
    }

    private func isFlagActive(flags: CGEventFlags, for shortcut: TriggerShortcut) -> Bool {
        switch shortcut {
        case .rightOption, .optionSpace: flags.contains(.maskAlternate)
        case .fnGlobe: flags.contains(.maskSecondaryFn)
        case .rightCommand: flags.contains(.maskCommand)
        case .rightControl: flags.contains(.maskControl)
        }
    }
}
