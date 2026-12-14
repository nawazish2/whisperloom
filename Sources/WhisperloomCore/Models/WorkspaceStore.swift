import Darwin
import Foundation
import Observation

public struct PreferencesPayload: Codable, Sendable {
    public var selectedEngine: EngineKind = .appleDictationANE
    public var memoryPolicy: MemoryPolicy = .zeroIdle
    public var hudStyle: HUDSurfaceStyle = .minimalBottom
    public var appearanceTheme: AppearanceTheme = .system
    public var shortcut: TriggerShortcut = .optionSpace
    public var doubleTapLock: Bool = true
    public var enableGuardedAIRewrite: Bool = true
    public var enableCommandMode: Bool = true
    public var enableAcousticFoley: Bool = true
    public var useAcousticPhraseBooster: Bool = true
    public var preserveClipboard: Bool = true
    public var preferDirectAXInsert: Bool = true
    public var enableWhisperAutoGain: Bool = true
    public var enableLiveProgressiveANE: Bool = true
    public var enableImplicitAXLearning: Bool = true
    public var muteSystemAudioWhileDictating: Bool = false
    public var keepHistory: Bool = true
    public var localeIdentifier: String = "en_US"
    public var selectedMicrophoneUID: String = ""
    public var enableAutoSendReturn: Bool = false
    public var autoSendBundleIDs: [String] = [
        "com.mitchellh.ghostty",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable"
    ]
    public var enableMeetingDetection: Bool = true
    public var blockedBundleIDs: [String] = Array(ImplicitLearningObserver.defaultBlockedBundleIDs).sorted()
    public var hasCompletedOnboarding: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedEngine = try c.decodeIfPresent(EngineKind.self, forKey: .selectedEngine) ?? .appleDictationANE
        memoryPolicy = try c.decodeIfPresent(MemoryPolicy.self, forKey: .memoryPolicy) ?? .zeroIdle
        hudStyle = try c.decodeIfPresent(HUDSurfaceStyle.self, forKey: .hudStyle) ?? .minimalBottom
        appearanceTheme = try c.decodeIfPresent(AppearanceTheme.self, forKey: .appearanceTheme) ?? .system
        shortcut = try c.decodeIfPresent(TriggerShortcut.self, forKey: .shortcut) ?? .optionSpace
        doubleTapLock = try c.decodeIfPresent(Bool.self, forKey: .doubleTapLock) ?? true
        enableGuardedAIRewrite = try c.decodeIfPresent(Bool.self, forKey: .enableGuardedAIRewrite) ?? true
        enableCommandMode = try c.decodeIfPresent(Bool.self, forKey: .enableCommandMode) ?? true
        enableAcousticFoley = try c.decodeIfPresent(Bool.self, forKey: .enableAcousticFoley) ?? true
        useAcousticPhraseBooster = try c.decodeIfPresent(Bool.self, forKey: .useAcousticPhraseBooster) ?? true
        preserveClipboard = try c.decodeIfPresent(Bool.self, forKey: .preserveClipboard) ?? true
        preferDirectAXInsert = try c.decodeIfPresent(Bool.self, forKey: .preferDirectAXInsert) ?? true
        enableWhisperAutoGain = try c.decodeIfPresent(Bool.self, forKey: .enableWhisperAutoGain) ?? true
        enableLiveProgressiveANE = try c.decodeIfPresent(Bool.self, forKey: .enableLiveProgressiveANE) ?? true
        enableImplicitAXLearning = try c.decodeIfPresent(Bool.self, forKey: .enableImplicitAXLearning) ?? true
        muteSystemAudioWhileDictating = try c.decodeIfPresent(Bool.self, forKey: .muteSystemAudioWhileDictating) ?? false
        keepHistory = try c.decodeIfPresent(Bool.self, forKey: .keepHistory) ?? true
        localeIdentifier = try c.decodeIfPresent(String.self, forKey: .localeIdentifier) ?? "en_US"
        selectedMicrophoneUID = try c.decodeIfPresent(String.self, forKey: .selectedMicrophoneUID) ?? ""
        enableAutoSendReturn = try c.decodeIfPresent(Bool.self, forKey: .enableAutoSendReturn) ?? false
        autoSendBundleIDs = try c.decodeIfPresent([String].self, forKey: .autoSendBundleIDs) ?? [
            "com.mitchellh.ghostty",
            "com.apple.Terminal",
            "com.googlecode.iterm2",
            "dev.warp.Warp-Stable"
        ]
        enableMeetingDetection = try c.decodeIfPresent(Bool.self, forKey: .enableMeetingDetection) ?? true
        blockedBundleIDs = try c.decodeIfPresent([String].self, forKey: .blockedBundleIDs)
            ?? Array(ImplicitLearningObserver.defaultBlockedBundleIDs).sorted()
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
    }
}

/// Persistent local store for Whisperloom preferences, custom vocabulary, app writing styles,
/// transcript history, and meeting records. Zero network sync; stored as atomic JSON in Application Support.
@Observable
@MainActor
public final class WorkspaceStore {
    public var preferences: PreferencesPayload {
        didSet { persist(preferences, to: "preferences.json") }
    }

    public var vocabulary: [VocabularyEntry] {
        didSet { persist(vocabulary, to: "vocabulary.json") }
    }

    public var styles: [WritingStyleProfile] {
        didSet { persist(styles, to: "styles.json") }
    }

    public var history: [HistoryRecord] {
        didSet { persist(history, to: "history.json") }
    }

    public var meetings: [MeetingRecord] {
        didSet { persist(meetings, to: "meetings.json") }
    }

    private let baseDirectory: URL

    public init(directoryOverride: URL? = nil) {
        let root: URL
        if let directoryOverride {
            root = directoryOverride
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            root = appSupport.appendingPathComponent("Whisperloom", isDirectory: true)
        }
        self.baseDirectory = root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        self.preferences = Self.load("preferences.json", from: root) ?? PreferencesPayload()
        self.vocabulary = Self.load("vocabulary.json", from: root) ?? VocabularyEntry.starterLexicon
        self.styles = Self.load("styles.json", from: root) ?? WritingStyleProfile.defaults
        self.history = Self.load("history.json", from: root) ?? []
        self.meetings = Self.load("meetings.json", from: root) ?? []
    }

    // MARK: - Computed Telemetry

    public var totalWordsDictated: Int {
        history.reduce(0) { $0 + $1.wordCount }
    }

    public var wordsToday: Int {
        let cal = Calendar.current
        return history
            .filter { cal.isDateInToday($0.timestamp) }
            .reduce(0) { $0 + $1.wordCount }
    }

    public var currentStreakDays: Int {
        let cal = Calendar.current
        let uniqueDays = Set(history.map { cal.startOfDay(for: $0.timestamp) })
        guard !uniqueDays.isEmpty else { return 0 }

        var streak = 0
        var day = cal.startOfDay(for: Date())
        if !uniqueDays.contains(day),
           let yesterday = cal.date(byAdding: .day, value: -1, to: day),
           uniqueDays.contains(yesterday) {
            day = yesterday
        }
        while uniqueDays.contains(day) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    public var speedMultiplierVsTyping: Double {
        guard averageWPM > 0 else { return 0 }
        return Double(averageWPM) / 44.0
    }

    public var averageWPM: Int {
        let valid = history.filter { $0.durationSeconds >= 0.8 && $0.wordCount >= 2 }
        guard !valid.isEmpty else { return 0 }
        let totalWords = Double(valid.reduce(0) { $0 + $1.wordCount })
        let totalMinutes = valid.reduce(0.0) { $0 + $1.durationSeconds } / 60.0
        guard totalMinutes > 0.01 else { return 0 }
        return min(300, Int(round(totalWords / totalMinutes)))
    }

    public var lastUtteranceWPM: Int {
        history.first(where: { $0.wordsPerMinute > 0 })?.wordsPerMinute ?? 0
    }

    /// Minutes saved compared against average 44 WPM manual keyboard typing.
    public var minutesSavedEstimate: Int {
        let typingMinutes = Double(totalWordsDictated) / 44.0
        let spokenMinutes = history.reduce(0.0) { $0 + $1.durationSeconds } / 60.0
        return max(0, Int(round(typingMinutes - spokenMinutes)))
    }

    public var formattedTimeSaved: String {
        let mins = minutesSavedEstimate
        if mins < 60 { return "\(mins)m" }
        let h = mins / 60
        let m = mins % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    public var medianASRLatencyMs: Int {
        let latencies = history.compactMap { $0.asrLatencyMs > 0 ? $0.asrLatencyMs : nil }.sorted()
        guard !latencies.isEmpty else { return 0 }
        return latencies[latencies.count / 2]
    }

    public func resolveStyle(for bundleID: String) -> WritingStyleProfile {
        if !bundleID.isEmpty,
           let matched = styles.first(where: { profile in
               profile.matchedBundleIDs.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
           }) {
            return matched
        }
        return styles.first(where: { $0.tone == .cleanNotes }) ?? WritingStyleProfile.defaults.last!
    }

    public func recordHistory(_ item: HistoryRecord) {
        guard preferences.keepHistory else { return }
        var updated = history
        updated.insert(item, at: 0)
        if updated.count > 250 {
            let evicted = updated.suffix(from: 250)
            for old in evicted {
                if let file = old.vaultAudioFile {
                    Task { await AudioVault.shared.delete(filename: file) }
                }
            }
            updated = Array(updated.prefix(250))
        }
        history = updated
    }

    /// Updates a history transcript and automatically learns vocabulary corrections if a word/phrase was fixed.
    @discardableResult
    public func applyUserCorrection(recordID: UUID, correctedText: String) -> VocabularyEntry? {
        guard let idx = history.firstIndex(where: { $0.id == recordID }) else { return nil }
        let original = history[idx].finalText
        history[idx].finalText = correctedText

        guard let pair = AtomicPasteEngine.inferLearnedVocabulary(original: original, corrected: correctedText) else {
            return nil
        }

        if let existingIdx = vocabulary.firstIndex(where: {
            $0.spoken.caseInsensitiveCompare(pair.spoken) == .orderedSame
        }) {
            vocabulary[existingIdx].replacement = pair.replacement
            vocabulary[existingIdx].useCount += 1
            return vocabulary[existingIdx]
        } else {
            let learned = VocabularyEntry(
                spoken: pair.spoken,
                replacement: pair.replacement,
                category: .learned,
                useCount: 1
            )
            vocabulary.insert(learned, at: 0)
            return learned
        }
    }

    public static nonisolated func currentFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let kr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024 * 1024)
    }

    private func persist<T: Encodable>(_ value: T, to filename: String) {
        let url = baseDirectory.appendingPathComponent(filename)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private static func load<T: Decodable>(_ filename: String, from dir: URL) -> T? {
        let url = dir.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(T.self, from: data)
    }
}
