import AppKit
import ApplicationServices
import Foundation

public struct ActiveAppContext: Sendable {
    public let appName: String
    public let bundleID: String
    public let windowTitle: String
    public let selectedText: String
    public let precedingCharacter: Character?
    public let caretScreenRect: CGRect?
    public let harvestedIdentifiers: [String]

    public var hasSelectionForCommandMode: Bool {
        !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public init(
        appName: String,
        bundleID: String,
        windowTitle: String = "",
        selectedText: String = "",
        precedingCharacter: Character? = nil,
        caretScreenRect: CGRect? = nil,
        harvestedIdentifiers: [String] = []
    ) {
        self.appName = appName
        self.bundleID = bundleID
        self.windowTitle = windowTitle
        self.selectedText = selectedText
        self.precedingCharacter = precedingCharacter
        self.caretScreenRect = caretScreenRect
        self.harvestedIdentifiers = harvestedIdentifiers
    }
}

/// Inspects the frontmost macOS application via Accessibility (`AXUIElement`) in < 3ms locally in RAM.
/// Captures selected text (for Command Mode), caret screen coordinates (for Caret Capsule HUD),
/// character preceding the cursor (for Smart Space insertion), and code symbols (for technical accuracy).
@MainActor
public enum AXContextHarvester {
    public static func capture() -> ActiveAppContext {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return ActiveAppContext(appName: "macOS", bundleID: "com.apple.finder")
        }

        let appName = frontApp.localizedName ?? "App"
        let bundleID = frontApp.bundleIdentifier ?? ""

        guard AXIsProcessTrusted() else {
            return ActiveAppContext(appName: appName, bundleID: bundleID)
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        let windowTitle = copyStringAttribute(appElement, attribute: kAXFocusedWindowAttribute) { window in
            copyDirectString(window, attribute: kAXTitleAttribute)
        } ?? ""

        var selectedText = ""
        var precedingChar: Character?
        var caretRect: CGRect?
        var surroundingSample = windowTitle

        if let focusedElement = copyElementAttribute(appElement, attribute: kAXFocusedUIElementAttribute) {
            if let sel = copyDirectString(focusedElement, attribute: kAXSelectedTextAttribute) {
                selectedText = sel
            }

            // Read selected range to inspect preceding character and caret bounds
            var rangeRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(
                focusedElement,
                kAXSelectedTextRangeAttribute as CFString,
                &rangeRef
            ) == .success,
               let rangeValue = rangeRef,
               CFGetTypeID(rangeValue) == AXValueGetTypeID() {
                let axRange = rangeValue as! AXValue
                var cfRange = CFRange()
                if AXValueGetValue(axRange, .cfRange, &cfRange) {
                    caretRect = queryCaretBounds(element: focusedElement, range: cfRange)
                    if cfRange.location > 0 {
                        var prevRange = CFRange(location: max(0, cfRange.location - 1), length: 1)
                        if let prevAXVal = AXValueCreate(.cfRange, &prevRange) {
                            var prevStrRef: CFTypeRef?
                            if AXUIElementCopyParameterizedAttributeValue(
                                focusedElement,
                                kAXStringForRangeParameterizedAttribute as CFString,
                                prevAXVal,
                                &prevStrRef
                            ) == .success,
                               let prevStr = prevStrRef as? String {
                                precedingChar = prevStr.last
                            }
                        }
                    }

                    // Sample up to 600 chars around cursor to harvest active code symbols
                    let sampleStart = max(0, cfRange.location - 350)
                    var contextRange = CFRange(location: sampleStart, length: 600)
                    if let ctxVal = AXValueCreate(.cfRange, &contextRange) {
                        var ctxRef: CFTypeRef?
                        if AXUIElementCopyParameterizedAttributeValue(
                            focusedElement,
                            kAXStringForRangeParameterizedAttribute as CFString,
                            ctxVal,
                            &ctxRef
                        ) == .success,
                           let ctxStr = ctxRef as? String {
                            surroundingSample += " " + ctxStr
                        }
                    }
                }
            } else if let fullValue = copyDirectString(focusedElement, attribute: kAXValueAttribute),
                      fullValue.count <= 2000 {
                surroundingSample += " " + fullValue
                precedingChar = fullValue.last
            }
        }

        let identifiers = harvestCodeIdentifiers(from: surroundingSample)

        return ActiveAppContext(
            appName: appName,
            bundleID: bundleID,
            windowTitle: windowTitle,
            selectedText: selectedText,
            precedingCharacter: precedingChar,
            caretScreenRect: caretRect,
            harvestedIdentifiers: identifiers
        )
    }

    /// Extracts camelCase, PascalCase, snake_case, and `.swift`/`.ts`/`.py` identifiers visible in the active editor.
    public nonisolated static func harvestCodeIdentifiers(from sample: String) -> [String] {
        guard !sample.isEmpty else { return [] }
        let pattern = "\\b(?:[A-Za-z]+_[A-Za-z0-9_]+|[a-z]+[A-Z][A-Za-z0-9]*|[A-Z][a-z0-9]+[A-Z][A-Za-z0-9]*|[A-Za-z0-9_-]+\\.(?:swift|ts|tsx|js|py|rs|go|md|json))\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(sample.startIndex..., in: sample)
        let matches = regex.matches(in: sample, range: nsRange)

        var seen = Set<String>()
        var results: [String] = []
        for match in matches {
            guard let range = Range(match.range, in: sample) else { continue }
            let token = String(sample[range])
            if token.count >= 3, token.count <= 48, seen.insert(token).inserted {
                results.append(token)
                if results.count >= 24 { break }
            }
        }
        return results
    }

    private static func queryCaretBounds(element: AXUIElement, range: CFRange) -> CGRect? {
        var caretRange = CFRange(location: range.location, length: max(range.length, 0))
        guard let rangeVal = AXValueCreate(.cfRange, &caretRange) else { return nil }
        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeVal,
            &boundsRef
        ) == .success,
              let boundsVal = boundsRef,
              CFGetTypeID(boundsVal) == AXValueGetTypeID() else {
            return nil
        }

        var rect = CGRect.zero
        guard AXValueGetValue(boundsVal as! AXValue, .cgRect, &rect),
              rect.width >= 0, rect.height > 0,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              (rect.origin.x != 0 || rect.origin.y != 0) else {
            return nil
        }

        // Convert Accessibility top-left screen coordinates to AppKit bottom-left screen coordinates
        if let primaryHeight = NSScreen.screens.first?.frame.height {
            let appKitY = primaryHeight - rect.origin.y - rect.height
            return CGRect(x: rect.origin.x, y: appKitY, width: rect.width, height: rect.height)
        }
        return nil
    }

    private static func copyElementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let unwrapped = value,
              CFGetTypeID(unwrapped) == AXUIElementGetTypeID() else {
            return nil
        }
        return (unwrapped as! AXUIElement)
    }

    private static func copyDirectString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let str = value as? String else {
            return nil
        }
        return str
    }

    private static func copyStringAttribute(
        _ element: AXUIElement,
        attribute: String,
        transform: (AXUIElement) -> String?
    ) -> String? {
        guard let child = copyElementAttribute(element, attribute: attribute) else { return nil }
        return transform(child)
    }
}
