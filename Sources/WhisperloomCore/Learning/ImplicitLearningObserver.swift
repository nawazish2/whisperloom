import AppKit
import ApplicationServices
import Foundation

public struct InferredCorrectionPair: Equatable, Hashable, Sendable {
    public let heard: String
    public let intended: String
    public let phoneticScore: Double
    public let looksLikeJargonOrProperNoun: Bool

    public init(heard: String, intended: String, phoneticScore: Double, looksLikeJargonOrProperNoun: Bool) {
        self.heard = heard
        self.intended = intended
        self.phoneticScore = phoneticScore
        self.looksLikeJargonOrProperNoun = looksLikeJargonOrProperNoun
    }
}

/// Post-paste implicit learning observer (Spec Section 7).
/// Watches the focused AX element for edits after dictation (1.8s debounce, 60s max window),
/// strictly blocks `AXSecureTextField` and user-blocklisted apps, fuzzy-aligns the inserted span,
/// and filters out rewrites using Double Metaphone + edit-ratio guards.
@MainActor
public final class ImplicitLearningObserver {
    public nonisolated static let defaultBlockedBundleIDs: Set<String> = [
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.dashlane.Dashlane",
        "com.lastpass.LastPass"
    ]

    private var activeObserver: AXObserver?
    private var observedElement: AXUIElement?
    private var debounceTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var focusObserver: NSObjectProtocol?

    private var pendingInsertedText: String = ""
    private var pendingBundleID: String = ""
    private var onCorrectionsDetected: (([InferredCorrectionPair], String) -> Void)?

    public init() {}

    /// Begins observing the currently focused element after an insertion.
    /// Automatically refuses to observe secure fields (`AXSecureTextField`) or blocklisted apps.
    public func beginWatching(
        insertedText: String,
        bundleID: String,
        blockedBundleIDs: Set<String>,
        onDetected: @escaping ([InferredCorrectionPair], String) -> Void
    ) {
        stopWatching()

        let trimmed = insertedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !blockedBundleIDs.contains(bundleID) else { return }
        guard AXIsProcessTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier == bundleID else { return }

        let appEl = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let unwrapped = focusedRef,
              CFGetTypeID(unwrapped) == AXUIElementGetTypeID() else { return }
        let focused = unwrapped as! AXUIElement

        // HARD SAFEGUARD: Never read or observe secure password fields
        guard !Self.isSecureElement(focused) else { return }

        var observer: AXObserver?
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let createStatus = AXObserverCreate(frontApp.processIdentifier, { _, _, _, userInfo in
            guard let userInfo else { return }
            let watcher = Unmanaged<ImplicitLearningObserver>.fromOpaque(userInfo).takeUnretainedValue()
            Task { @MainActor in
                watcher.scheduleDebouncedDiff()
            }
        }, &observer)

        guard createStatus == .success, let observer else { return }

        let addStatus = AXObserverAddNotification(observer, focused, kAXValueChangedNotification as CFString, refcon)
        guard addStatus == .success else { return }

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)

        self.activeObserver = observer
        self.observedElement = focused
        self.pendingInsertedText = trimmed
        self.pendingBundleID = bundleID
        self.onCorrectionsDetected = onDetected

        // Stop watching if focus switches to another app
        focusObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopWatching()
            }
        }

        // Hard 60-second ceiling
        expiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(60))
            self?.stopWatching()
        }
    }

    public func stopWatching() {
        debounceTask?.cancel()
        debounceTask = nil
        expiryTask?.cancel()
        expiryTask = nil

        if let obs = focusObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            focusObserver = nil
        }

        if let observer = activeObserver {
            if let el = observedElement {
                AXObserverRemoveNotification(observer, el, kAXValueChangedNotification as CFString)
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        activeObserver = nil
        observedElement = nil
        pendingInsertedText = ""
        pendingBundleID = ""
        onCorrectionsDetected = nil
    }

    private func scheduleDebouncedDiff() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1800))
            guard let self, !Task.isCancelled, let el = self.observedElement else { return }
            guard !Self.isSecureElement(el) else {
                self.stopWatching()
                return
            }

            var valRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &valRef) == .success,
                  let currentFieldText = valRef as? String else { return }

            let pairs = Self.extractCorrections(
                originalInsertion: self.pendingInsertedText,
                currentFieldText: currentFieldText
            )
            if !pairs.isEmpty {
                let bundle = self.pendingBundleID
                let callback = self.onCorrectionsDetected
                self.stopWatching()
                callback?(pairs, bundle)
            }
        }
    }

    public static func isSecureElement(_ element: AXUIElement) -> Bool {
        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String,
           role == "AXSecureTextField" {
            return true
        }
        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String,
           subrole == kAXSecureTextFieldSubrole as String {
            return true
        }
        return false
    }

    // MARK: - Stage 3 & 4: Fuzzy Region Alignment + Correction-vs-Rewrite Filter (Pure, Unit-Testable)

    /// Locates `originalInsertion` inside `currentFieldText` using fuzzy word anchoring,
    /// extracts 1-to-3 word n-gram replacements, and filters out semantic rewrites, punctuation-only edits,
    /// and low-confidence alignments.
    public nonisolated static func extractCorrections(
        originalInsertion: String,
        currentFieldText: String
    ) -> [InferredCorrectionPair] {
        let origWords = tokenizeWords(originalInsertion)
        let fieldWords = tokenizeWords(currentFieldText)
        guard !origWords.isEmpty, !fieldWords.isEmpty else { return [] }

        // Align original insertion inside the possibly much larger field text
        guard let alignedSlice = alignRegion(original: origWords, inside: fieldWords) else {
            return []
        }

        // Prefix/suffix trim to isolate edited spans
        var p = 0
        while p < origWords.count, p < alignedSlice.count,
              origWords[p].caseInsensitiveCompare(alignedSlice[p]) == .orderedSame {
            p += 1
        }
        var oe = origWords.count
        var ae = alignedSlice.count
        while oe > p, ae > p,
              origWords[oe - 1].caseInsensitiveCompare(alignedSlice[ae - 1]) == .orderedSame {
            oe -= 1
            ae -= 1
        }

        let heardTokens = Array(origWords[p..<oe])
        let intendedTokens = Array(alignedSlice[p..<ae])

        // No word-level change (e.g., punctuation or capitalization tweak only) -> ignore
        guard !heardTokens.isEmpty, !intendedTokens.isEmpty else { return [] }

        // Rewrite filter 1: If > 40% of the sentence changed (for sentences >= 4 words), it's a rewrite -> learn nothing
        if origWords.count >= 4 {
            let changedFraction = Double(max(heardTokens.count, intendedTokens.count)) / Double(origWords.count)
            if changedFraction > 0.40 {
                return []
            }
        }

        // Only learn compact 1-3 word n-gram corrections ("mango's -> Mongoose", "my sequel -> MySQL", "cube control -> kubectl")
        guard heardTokens.count <= 3, intendedTokens.count <= 3 else { return [] }

        let heard = heardTokens.joined(separator: " ")
        let intended = intendedTokens.joined(separator: " ")

        // Rewrite filter 2: Ignore pure casing-only tweaks on common English words
        if heard.caseInsensitiveCompare(intended) == .orderedSame {
            return []
        }

        // Rewrite filter 3: Never learn replacements targeting single protected common words
        if heardTokens.count == 1, DoubleMetaphone.protectedCommonWords.contains(heard.lowercased()) {
            return []
        }

        // Rewrite filter 4: Must sound alike via Double Metaphone + character similarity ("good -> excellent" rejected!)
        let score = DoubleMetaphone.phoneticCorrectionScore(heard: heard, intended: intended)
        guard score >= 0.56 else { return [] }

        let jargon = looksLikeProperNounOrJargon(intended)
        return [
            InferredCorrectionPair(
                heard: heard,
                intended: intended,
                phoneticScore: score,
                looksLikeJargonOrProperNoun: jargon
            )
        ]
    }

    private nonisolated static func alignRegion(original: [String], inside field: [String]) -> [String]? {
        if field.count <= original.count + 2 {
            return field
        }

        let windowLen = original.count
        guard field.count >= windowLen else { return field }

        var bestScore = 0.0
        var bestRange: Range<Int>?
        let origLower = Set(original.map { $0.lowercased() })
        let firstLower = original.first?.lowercased() ?? ""
        let lastLower = original.last?.lowercased() ?? ""

        for start in 0...(field.count - windowLen) {
            let end = start + windowLen
            let slice = field[start..<end]
            let matches = slice.filter { origLower.contains($0.lowercased()) }.count
            var score = Double(matches) / Double(max(windowLen, 1))
            // Tie-breaker bonus for exact boundary anchors (start/end word of the insertion)
            if field[start].lowercased() == firstLower { score += 0.15 }
            if field[end - 1].lowercased() == lastLower { score += 0.15 }

            if score > bestScore {
                bestScore = score
                bestRange = start..<end
            }
        }

        guard bestScore >= 0.60, let range = bestRange else { return nil }
        return Array(field[range])
    }

    private nonisolated static func tokenizeWords(_ s: String) -> [String] {
        s.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"()[]{}")) }
            .filter { !$0.isEmpty }
    }

    public nonisolated static func looksLikeProperNounOrJargon(_ term: String) -> Bool {
        if term.contains(where: { $0 == "_" || $0 == "-" || $0 == "." }) { return true }
        let letters = term.filter(\.isLetter)
        guard !letters.isEmpty else { return false }
        let upperCount = letters.filter(\.isUppercase).count
        // Acronym (SQL, MLX, GRDB) or CamelCase (MySQL, SwiftUI, CoreML) or Capitalized Name/Brand (Mongoose)
        if upperCount >= 2 { return true }
        if term.first?.isUppercase == true && term.count >= 4 { return true }
        return false
    }
}
