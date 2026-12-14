import Foundation

public enum WorkspaceSection: String, CaseIterable, Identifiable, Sendable {
    case home
    case insights
    case history
    case vocabulary
    case styles
    case meetings
    case files
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: "Home"
        case .insights: "Insights"
        case .history: "History"
        case .vocabulary: "Vocabulary"
        case .styles: "Styles"
        case .meetings: "Meetings"
        case .files: "Transcribe"
        case .settings: "Settings"
        }
    }

    public var icon: String {
        switch self {
        case .home: "house"
        case .insights: "chart.bar"
        case .history: "clock"
        case .vocabulary: "textformat.abc"
        case .styles: "sparkles"
        case .meetings: "person.2"
        case .files: "waveform.badge.plus"
        case .settings: "gearshape"
        }
    }
}

public enum EngineKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case parakeetUltraANE
    case parakeetV3ANE
    case parakeetV2ANE
    case parakeet110mANE
    case appleDictationANE
    case appleSpeechANE

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .parakeetUltraANE: "Parakeet Ultra (0.6B)"
        case .parakeetV3ANE: "Parakeet TDT v3 (0.6B)"
        case .parakeetV2ANE: "Parakeet TDT v2 (0.6B English)"
        case .parakeet110mANE: "Parakeet TDT-CTC 110M"
        case .appleDictationANE: "Apple Neural Dictation"
        case .appleSpeechANE: "Apple SpeechAnalyzer"
        }
    }

    public var badge: String {
        switch self {
        case .parakeetUltraANE: "ANE · 25 Languages · Highest Accuracy"
        case .parakeetV3ANE: "ANE · 25 Languages · Balanced"
        case .parakeetV2ANE: "ANE · English Specialist"
        case .parakeet110mANE: "ANE · Ultra-Low RAM"
        case .appleDictationANE: "Built-in · 0 MB Download"
        case .appleSpeechANE: "Built-in · Live Stream"
        }
    }

    public var hardwareNote: String {
        switch self {
        case .parakeetUltraANE:
            "Moondream-refined Parakeet TDT v3 running on the 16-core Apple Neural Engine with optional CTC acoustic phrase boosting. 0% GPU."
        case .parakeetV3ANE:
            "Open-source NVIDIA Parakeet TDT v3 compiled for Core ML on the Apple Neural Engine. 0% GPU, ~150x real-time speed."
        case .parakeetV2ANE:
            "English-focused Parakeet TDT v2 running on the Apple Neural Engine via Core ML with Silero VAD."
        case .parakeet110mANE:
            "Compact 110M English Parakeet model for lowest memory footprint and instant Neural Engine warm-up."
        case .appleDictationANE:
            "macOS 26 system speech daemon with live partial words and zero in-app model RAM."
        case .appleSpeechANE:
            "macOS 26 verbatim SpeechTranscriber running in Apple's shared system daemon."
        }
    }

    public var requiresDownload: Bool {
        switch self {
        case .parakeetUltraANE, .parakeetV3ANE, .parakeetV2ANE, .parakeet110mANE: true
        case .appleDictationANE, .appleSpeechANE: false
        }
    }

    public var approximateSizeLabel: String {
        switch self {
        case .parakeetUltraANE: "~630 MB Core ML"
        case .parakeetV3ANE, .parakeetV2ANE: "~460 MB Core ML"
        case .parakeet110mANE: "~230 MB Core ML"
        case .appleDictationANE, .appleSpeechANE: "0 MB (System)"
        }
    }
}

public enum AppearanceTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case dark
    case archivalPaper

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "System"
        case .dark: "Obsidian Dark"
        case .archivalPaper: "Archival Paper"
        }
    }
}

public enum MemoryPolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    case zeroIdle
    case balanced
    case alwaysWarm

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .zeroIdle: "Zero Idle (45s eviction)"
        case .balanced: "Balanced (5m eviction)"
        case .alwaysWarm: "Instant (Keep ANE warm)"
        }
    }

    public var idleSeconds: TimeInterval? {
        switch self {
        case .zeroIdle: 45
        case .balanced: 300
        case .alwaysWarm: nil
        }
    }

    public var summary: String {
        switch self {
        case .zeroIdle: "Drops back under ~40 MB RAM shortly after each dictation."
        case .balanced: "Keeps Neural Engine weights ready across active bursts, then unloads."
        case .alwaysWarm: "Keeps Core ML weights resident for zero warm-up delay."
        }
    }
}

public enum HUDSurfaceStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case notchFusion
    case caretCapsule
    case minimalBottom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .notchFusion: "Notch Fusion"
        case .caretCapsule: "Caret Capsule"
        case .minimalBottom: "Floating Dock Pill"
        }
    }

    public var subtitle: String {
        switch self {
        case .notchFusion: "Expands seamlessly out of the MacBook camera housing; uses glass capsule on external displays."
        case .caretCapsule: "Anchors a machined glass pill directly beside your active text cursor."
        case .minimalBottom: "Rests quietly above the Dock without moving across the screen."
        }
    }
}

public enum TriggerShortcut: String, CaseIterable, Identifiable, Codable, Sendable {
    case optionSpace
    case rightOption
    case fnGlobe
    case rightCommand
    case rightControl

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .optionSpace: "Option + Space (⌥ Space)"
        case .rightOption: "Right Option (Right ⌥)"
        case .fnGlobe: "Fn / Globe (🌐)"
        case .rightCommand: "Right Command (Right ⌘)"
        case .rightControl: "Right Control (Right ⌃)"
        }
    }

    public var pillGlyph: String {
        switch self {
        case .optionSpace: "⌥ Space"
        case .rightOption: "Right ⌥"
        case .fnGlobe: "Fn"
        case .rightCommand: "Right ⌘"
        case .rightControl: "Right ⌃"
        }
    }
}

public enum StyleTone: String, CaseIterable, Identifiable, Codable, Sendable {
    case codeAndTerminal
    case personalChat
    case workEmail
    case cleanNotes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .codeAndTerminal: "Code & Terminal"
        case .personalChat: "Personal & Chat"
        case .workEmail: "Work & Email"
        case .cleanNotes: "Notes & Verbatim"
        }
    }
}

public struct WritingStyleProfile: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var tone: StyleTone
    public var name: String
    public var subtitle: String
    public var instructions: String
    public var matchedBundleIDs: [String]
    public var preserveTechnicalIdentifiers: Bool
    public var removeFillersAndSelfCorrections: Bool
    public var formatSpokenLists: Bool

    public init(
        id: UUID = UUID(),
        tone: StyleTone,
        name: String,
        subtitle: String,
        instructions: String,
        matchedBundleIDs: [String],
        preserveTechnicalIdentifiers: Bool,
        removeFillersAndSelfCorrections: Bool,
        formatSpokenLists: Bool
    ) {
        self.id = id
        self.tone = tone
        self.name = name
        self.subtitle = subtitle
        self.instructions = instructions
        self.matchedBundleIDs = matchedBundleIDs
        self.preserveTechnicalIdentifiers = preserveTechnicalIdentifiers
        self.removeFillersAndSelfCorrections = removeFillersAndSelfCorrections
        self.formatSpokenLists = formatSpokenLists
    }

    public static let defaults: [WritingStyleProfile] = [
        WritingStyleProfile(
            tone: .codeAndTerminal,
            name: "Code & Terminal",
            subtitle: "Cursor, Xcode, VS Code, Ghostty, Terminal",
            instructions: "Preserve exact technical symbols, file paths, CLI flags, and acronyms. Do not add conversational fluff or force trailing periods on short shell commands.",
            matchedBundleIDs: [
                "com.apple.dt.Xcode",
                "com.todesktop.230313mzl4w4u92",
                "com.microsoft.VSCode",
                "dev.zed.Zed",
                "com.mitchellh.ghostty",
                "com.googlecode.iterm2",
                "dev.warp.Warp-Stable",
                "com.apple.Terminal"
            ],
            preserveTechnicalIdentifiers: true,
            removeFillersAndSelfCorrections: true,
            formatSpokenLists: false
        ),
        WritingStyleProfile(
            tone: .personalChat,
            name: "Personal & Chat",
            subtitle: "Messages, Slack, Discord, WhatsApp, Telegram",
            instructions: "Keep phrasing natural, direct, and conversational. Remove stutters and false starts without making the tone stiff or corporate.",
            matchedBundleIDs: [
                "com.apple.MobileSMS",
                "com.tinyspeck.slackmacgap",
                "com.hnc.Discord",
                "net.whatsapp.WhatsApp",
                "ru.keepcoder.Telegram"
            ],
            preserveTechnicalIdentifiers: true,
            removeFillersAndSelfCorrections: true,
            formatSpokenLists: false
        ),
        WritingStyleProfile(
            tone: .workEmail,
            name: "Work & Docs",
            subtitle: "Mail, Notion, Linear, Superhuman, Browsers",
            instructions: "Format into crisp, well-punctuated prose. Turn clearly enumerated items into clean bullet points and resolve mid-sentence self-corrections.",
            matchedBundleIDs: [
                "com.apple.mail",
                "com.superhuman.electron",
                "notion.id",
                "com.linear",
                "com.apple.Safari",
                "company.thebrowser.Browser",
                "com.google.Chrome"
            ],
            preserveTechnicalIdentifiers: true,
            removeFillersAndSelfCorrections: true,
            formatSpokenLists: true
        ),
        WritingStyleProfile(
            tone: .cleanNotes,
            name: "Notes & Verbatim",
            subtitle: "Apple Notes, Obsidian, Bear, Default fallback",
            instructions: "Keep the speaker's exact words while fixing punctuation collisions and custom vocabulary.",
            matchedBundleIDs: [
                "com.apple.Notes",
                "md.obsidian",
                "net.shinyfrog.bear"
            ],
            preserveTechnicalIdentifiers: true,
            removeFillersAndSelfCorrections: false,
            formatSpokenLists: true
        )
    ]
}

public enum VocabularyCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case jargon
    case code
    case name
    case snippet
    case learned

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .jargon: "Tech & Jargon"
        case .code: "Code Symbol"
        case .name: "Name / Brand"
        case .snippet: "Voice Snippet"
        case .learned: "Auto-Learned"
        }
    }
}

public struct VocabularyEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var spoken: String
    public var replacement: String
    public var category: VocabularyCategory
    public var useCount: Int

    public init(
        id: UUID = UUID(),
        spoken: String,
        replacement: String,
        category: VocabularyCategory = .jargon,
        useCount: Int = 0
    ) {
        self.id = id
        self.spoken = spoken
        self.replacement = replacement
        self.category = category
        self.useCount = useCount
    }

    public static let starterLexicon: [VocabularyEntry] = [
        VocabularyEntry(spoken: "ramp bloating", replacement: "RAM bloating", category: .learned),
        VocabularyEntry(spoken: "vibecoated", replacement: "vibe-coded", category: .learned),
        VocabularyEntry(spoken: "vibe coated", replacement: "vibe-coded", category: .learned),
        VocabularyEntry(spoken: "granula", replacement: "Granola", category: .name),
        VocabularyEntry(spoken: "whisper flow", replacement: "Wispr Flow", category: .name),
        VocabularyEntry(spoken: "better whisper", replacement: "BetterWispr", category: .name),
        VocabularyEntry(spoken: "mlx", replacement: "MLX", category: .jargon),
        VocabularyEntry(spoken: "core ml", replacement: "Core ML", category: .jargon),
        VocabularyEntry(spoken: "neural engine", replacement: "Neural Engine", category: .jargon),
        VocabularyEntry(spoken: "apple silicon", replacement: "Apple Silicon", category: .jargon),
        VocabularyEntry(spoken: "macos", replacement: "macOS", category: .jargon),
        VocabularyEntry(spoken: "swift ui", replacement: "SwiftUI", category: .code),
        VocabularyEntry(spoken: "xcode", replacement: "Xcode", category: .name),
        VocabularyEntry(spoken: "github", replacement: "GitHub", category: .name)
    ]
}

public struct HistoryRecord: Identifiable, Codable, Hashable, Sendable {
    public enum Status: Codable, Hashable, Sendable {
        case completed
        case failed(String)
    }

    public var id: UUID
    public var timestamp: Date
    public var finalText: String
    public var rawText: String
    public var appName: String
    public var appBundleID: String
    public var styleName: String
    public var engineName: String
    public var durationSeconds: TimeInterval
    public var asrLatencyMs: Int
    public var postLatencyMs: Int
    public var wordCount: Int
    public var vaultAudioFile: String?
    public var status: Status
    public var wasCommandMode: Bool

    public var wordsPerMinute: Int {
        guard durationSeconds >= 0.4, wordCount > 0 else { return 0 }
        let raw = Double(wordCount) / (durationSeconds / 60.0)
        return min(320, max(1, Int(round(raw))))
    }

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        finalText: String,
        rawText: String,
        appName: String,
        appBundleID: String,
        styleName: String,
        engineName: String,
        durationSeconds: TimeInterval,
        asrLatencyMs: Int,
        postLatencyMs: Int,
        wordCount: Int,
        vaultAudioFile: String? = nil,
        status: Status = .completed,
        wasCommandMode: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.finalText = finalText
        self.rawText = rawText
        self.appName = appName
        self.appBundleID = appBundleID
        self.styleName = styleName
        self.engineName = engineName
        self.durationSeconds = durationSeconds
        self.asrLatencyMs = asrLatencyMs
        self.postLatencyMs = postLatencyMs
        self.wordCount = wordCount
        self.vaultAudioFile = vaultAudioFile
        self.status = status
        self.wasCommandMode = wasCommandMode
    }
}

public struct MeetingSegment: Identifiable, Codable, Hashable, Sendable {
    public enum Speaker: String, Codable, Hashable, Sendable {
        case me = "Me"
        case them = "Them"
    }

    public var id: UUID
    public var speaker: Speaker
    public var timestampOffset: TimeInterval
    public var text: String

    public init(id: UUID = UUID(), speaker: Speaker, timestampOffset: TimeInterval, text: String) {
        self.id = id
        self.speaker = speaker
        self.timestampOffset = timestampOffset
        self.text = text
    }
}

public struct MeetingQAExchange: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var question: String
    public var answer: String
    public var askedAt: Date

    public init(id: UUID = UUID(), question: String, answer: String, askedAt: Date = Date()) {
        self.id = id
        self.question = question
        self.answer = answer
        self.askedAt = askedAt
    }
}

public struct MeetingRecord: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var durationSeconds: TimeInterval
    public var segments: [MeetingSegment]
    public var summary: String
    public var actionItems: [String]
    public var keyDecisions: [String]
    public var qaHistory: [MeetingQAExchange]

    public init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date = Date(),
        durationSeconds: TimeInterval = 0,
        segments: [MeetingSegment] = [],
        summary: String = "",
        actionItems: [String] = [],
        keyDecisions: [String] = [],
        qaHistory: [MeetingQAExchange] = []
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
        self.segments = segments
        self.summary = summary
        self.actionItems = actionItems
        self.keyDecisions = keyDecisions
        self.qaHistory = qaHistory
    }
}

public enum SessionPhase: Equatable, Sendable {
    case idle
    case warmingEngine
    case listening(locked: Bool, isCommandMode: Bool)
    case transcribing
    case polishing
    case tooQuiet
    case cancelled(canUndo: Bool)
    case unpasted(text: String)
    case sending(appName: String)
    case meetingDetected(platform: String, title: String)
    case committed(preview: String, wpm: Int, lowConfidenceWords: [TranscriberConfidenceWord])
    case permissionRevoked(message: String, settingsAnchor: String)
    case error(String)

    public var isRecordingOrBusy: Bool {
        switch self {
        case .idle, .tooQuiet, .cancelled, .unpasted, .sending, .meetingDetected, .committed, .permissionRevoked, .error: false
        case .warmingEngine, .listening, .transcribing, .polishing: true
        }
    }
}
