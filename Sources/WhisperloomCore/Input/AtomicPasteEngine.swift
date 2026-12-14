import AppKit
import ApplicationServices
import Carbon
import Foundation

/// Atomic clipboard-preserving paste engine + adaptive correction detector.
/// Every dictated utterance pastes in a single atomic operation so `Cmd+Z` undoes it in one step.
@MainActor
public final class AtomicPasteEngine {
    private struct ClipboardBackup {
        let items: [[NSPasteboard.PasteboardType: Data]]
    }

    public init() {}

    public func paste(
        text: String,
        preferDirectAX: Bool = true,
        preserveClipboard: Bool = true
    ) async {
        guard !text.isEmpty else { return }

        // Fast path (< 1ms, zero clipboard touch): direct Accessibility insertion for native macOS text fields
        if preferDirectAX, tryDirectAXInsertion(text: text) {
            return
        }

        let pb = NSPasteboard.general
        let backup = preserveClipboard ? snapshot(pb) : nil
        let prevCount = pb.changeCount

        pasteboardWrite(pb, text: text)
        let ourChangeCount = pb.changeCount

        // Tight 8ms settle so Cmd+V fires instantaneously while still letting target apps observe the pasteboard change
        try? await Task.sleep(for: .milliseconds(8))
        synthesizeCmdV()

        if let backup {
            // Non-blocking clipboard restore so the coordinator returns immediately with zero cooldown
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                guard let self else { return }
                if pb.changeCount == ourChangeCount || pb.changeCount == prevCount + 1 {
                    self.restore(backup, to: pb)
                }
            }
        }
    }

    /// Inserts text directly via Accessibility (`kAXSelectedTextAttribute`) in native AppKit/SwiftUI text views
    /// without touching `NSPasteboard` at all. Skips Electron/web views where AX writes are unreliable.
    private func tryDirectAXInsertion(text: String) -> Bool {
        guard AXIsProcessTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier else {
            return false
        }

        // Known Chromium/Electron/Terminal apps work more reliably with atomic Cmd+V
        let forcePasteBundles: Set<String> = [
            "com.google.Chrome",
            "company.thebrowser.Browser",
            "com.microsoft.VSCode",
            "com.todesktop.230313mzl4w4u92", // Cursor
            "com.tinyspeck.slackmacgap",
            "com.hnc.Discord",
            "com.mitchellh.ghostty",
            "com.googlecode.iterm2",
            "dev.warp.Warp-Stable",
            "com.apple.Terminal",
            "notion.id",
            "com.linear",
            "md.obsidian"
        ]
        if forcePasteBundles.contains(bundleID) {
            return false
        }

        let appEl = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let unwrapped = focusedRef,
              CFGetTypeID(unwrapped) == AXUIElementGetTypeID() else {
            return false
        }
        let focused = unwrapped as! AXUIElement

        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXRoleAttribute as CFString, &roleRef) == .success,
              let role = roleRef as? String,
              (role == kAXTextFieldRole as String || role == kAXTextAreaRole as String || role == kAXComboBoxRole as String) else {
            return false
        }

        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(focused, kAXSelectedTextAttribute as CFString, &settable) == .success,
              settable.boolValue else {
            return false
        }

        let result = AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFTypeRef)
        return result == .success
    }

    private func pasteboardWrite(_ pb: NSPasteboard, text: String) {
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// Compares a user-edited transcript from History against the original transcript to extract
    /// single-word or short-phrase adaptive vocabulary corrections automatically.
    public nonisolated static func inferLearnedVocabulary(
        original: String,
        corrected: String
    ) -> (spoken: String, replacement: String)? {
        let origTokens = original
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }

        let corrTokens = corrected
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }

        guard !origTokens.isEmpty, !corrTokens.isEmpty, origTokens != corrTokens else {
            return nil
        }

        // Common prefix & suffix stripping to isolate the changed span
        var prefixLen = 0
        while prefixLen < origTokens.count,
              prefixLen < corrTokens.count,
              origTokens[prefixLen].caseInsensitiveCompare(corrTokens[prefixLen]) == .orderedSame {
            prefixLen += 1
        }

        var origEnd = origTokens.count
        var corrEnd = corrTokens.count
        while origEnd > prefixLen,
              corrEnd > prefixLen,
              origTokens[origEnd - 1].caseInsensitiveCompare(corrTokens[corrEnd - 1]) == .orderedSame {
            origEnd -= 1
            corrEnd -= 1
        }

        let spokenSlice = origTokens[prefixLen..<origEnd]
        let replacementSlice = corrTokens[prefixLen..<corrEnd]

        guard !spokenSlice.isEmpty,
              !replacementSlice.isEmpty,
              spokenSlice.count <= 3,
              replacementSlice.count <= 3 else {
            return nil
        }

        let spoken = spokenSlice.joined(separator: " ")
        let replacement = replacementSlice.joined(separator: " ")
        guard spoken.count >= 2, replacement.count >= 2, spoken != replacement else {
            return nil
        }
        return (spoken, replacement)
    }

    /// Synthesizes a Return keystroke for Auto-Send apps (e.g. Claude Code / Ghostty / Terminal / Slack).
    public func synthesizeReturn() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyReturn = CGKeyCode(kVK_Return)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyReturn, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyReturn, keyDown: false) else {
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func synthesizeCmdV() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyV = CGKeyCode(kVK_ANSI_V)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: false) else {
            return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func snapshot(_ pb: NSPasteboard) -> ClipboardBackup {
        let captured = (pb.pasteboardItems ?? []).map { item in
            var map: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    map[type] = data
                }
            }
            return map
        }
        return ClipboardBackup(items: captured)
    }

    private func restore(_ backup: ClipboardBackup, to pb: NSPasteboard) {
        pb.clearContents()
        guard !backup.items.isEmpty else { return }
        let items: [NSPasteboardItem] = backup.items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        pb.writeObjects(items)
    }
}
