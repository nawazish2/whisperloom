import AppKit
import FluidAudio
import Foundation
import Observation

/// Master orchestrator binding shortcut triggers, zero-alloc audio ring capture, 24-band Bark FFT telemetry,
/// Core ML Apple Neural Engine Parakeet TDT + macOS 26 SpeechAnalyzer, Guarded Intelligence, Smart-Space Paste,
/// Silicon Memory Governor, and local Meeting Notes.
@Observable
@MainActor
public final class WhisperloomSessionCoordinator {
    public let store: WorkspaceStore
    public let permissions: SystemPermissions
    public let aneEngine: ANEEngineManager
    public let meetings: MeetingSessionController
    public let mediaStudio: MediaTranscriptionService
    public let calendarService: CalendarMeetingsService
    public let learningDB: SQLiteLearningStore?
    public private(set) var availableMicrophones: [AudioInputDevice] = []

    // Live UI & HUD state
    public private(set) var phase: SessionPhase = .idle
    public private(set) var spectrumBands: [Float] = Array(repeating: 0.04, count: BarkSpectrumAnalyzer.bandCount)
    public private(set) var rmsEnergy: Float = 0
    public private(set) var streamingPreview: String = ""
    public private(set) var liveTranscript: LiveTranscriptParts = LiveTranscriptParts()
    public private(set) var recordingElapsedSeconds: TimeInterval = 0
    public private(set) var activeContext: ActiveAppContext?
    public private(set) var activeStyleName: String = "Notes & Verbatim"
    public private(set) var shortcutTapRunning: Bool = false
    public private(set) var shortcutStatusError: String?

    // Silicon telemetry, learning metrics, & model installation state
    public private(set) var footprintMB: Double = 0
    public private(set) var isANEWeightsLoaded: Bool = false
    public private(set) var loadedANETitle: String?
    public private(set) var installProgress: ModelInstallProgress?
    public private(set) var installError: String?
    public private(set) var lastLearnedBanner: VocabularyEntry?
    public private(set) var learningAnalytics = LearningAnalyticsSnapshot()
    public private(set) var pendingSuggestions: [LearnedVocabularyRow] = []
    public private(set) var contactsImportStatus: String?

    // Interactive Sandbox inside Whisperloom Home / Onboarding
    public var isSandboxFocused: Bool = false
    public var sandboxText: String = ""
    public private(set) var lastTelemetryBadge: String = "ANE Ready · 0% GPU"

    public var onHUDChange: ((Bool, ActiveAppContext?) -> Void)?

    private let audioCapture = AudioRingCapture()
    private let shortcutMonitor = GlobalShortcutMonitor()
    private let pasteEngine = AtomicPasteEngine()
    private let intelligence = TranscriptIntelligenceEngine()
    private let audioDucker = SystemAudioDucker()
    private let implicitLearner = ImplicitLearningObserver()
    private let meetingDetector = MeetingActivityDetector()
    private var audioDeviceObserver: AudioDeviceChangeObserver?
    private var sleepWakeObservers: [NSObjectProtocol] = []
    private var pendingAutoSendTask: Task<Void, Never>?
    private var activeDetectedCall: DetectedCall?

    private var systemSpeechRunner: AppleSystemSpeechRunner?
    private var progressiveReuseContext: BatchWindowReuseContext?
    private var wordAgreement = StreamingWordAgreement()
    private var cancelledAudioRecovery: (samples: ContiguousArray<Float>, duration: TimeInterval, context: ActiveAppContext)?
    private var progressivePreviewTask: Task<Void, Never>?
    private var idleEvictionTask: Task<Void, Never>?
    private var hudDismissTask: Task<Void, Never>?
    private var elapsedTimerTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    private var pendingCommitAfterWarmup: Bool = false
    private var recordingBeganUptime: TimeInterval = 0

    public init(
        store: WorkspaceStore = WorkspaceStore(),
        permissions: SystemPermissions = SystemPermissions()
    ) {
        let ane = ANEEngineManager()
        self.store = store
        self.permissions = permissions
        self.aneEngine = ane
        self.meetings = MeetingSessionController(aneEngine: ane)
        self.mediaStudio = MediaTranscriptionService(aneEngine: ane)
        self.calendarService = CalendarMeetingsService()
        self.learningDB = try? SQLiteLearningStore()
        self.footprintMB = WorkspaceStore.currentFootprintMB()
        self.availableMicrophones = AudioInputDeviceManager.availableInputs()

        seedSQLiteIfEmpty()
        learningDB?.pruneStaleCandidates()
        refreshLearningMetrics()

        // Auto-select highest-accuracy installed Parakeet model on first run
        if store.preferences.selectedEngine == .appleDictationANE, !store.preferences.hasCompletedOnboarding {
            if ane.isModelInstalled(.parakeetUltraANE) {
                store.preferences.selectedEngine = .parakeetUltraANE
            } else if ane.isModelInstalled(.parakeetV3ANE) {
                store.preferences.selectedEngine = .parakeetV3ANE
            }
        }

        wireShortcutMonitor()
        wireMeetingDetector()
        wireHardwareAndSleepLifecycle()
        syncShortcutAndPermissions()
        startPermissionWatcher()
        Task { await AudioVault.shared.pruneExpired() }
        if store.preferences.memoryPolicy != .zeroIdle,
           store.preferences.selectedEngine.requiresDownload,
           ane.isModelInstalled(store.preferences.selectedEngine) {
            let engineToWarm = store.preferences.selectedEngine
            Task { try? await ane.prewarm(kind: engineToWarm) }
        }
    }

    // MARK: - Lifecycle & Telemetry

    public func syncShortcutAndPermissions() {
        permissions.refresh()
        shortcutMonitor.shortcut = store.preferences.shortcut
        shortcutMonitor.doubleTapLockEnabled = store.preferences.doubleTapLock
        shortcutTapRunning = shortcutMonitor.start()
        shortcutStatusError = shortcutMonitor.lastError
        Task { await refreshSiliconTelemetry() }
    }

    public func refreshSiliconTelemetry() async {
        isANEWeightsLoaded = await aneEngine.isANEModelResident
        loadedANETitle = await aneEngine.residentEngineTitle
        footprintMB = WorkspaceStore.currentFootprintMB()
    }

    public func isEngineInstalled(_ kind: EngineKind) -> Bool {
        aneEngine.isModelInstalled(kind)
    }

    public func downloadAndActivate(_ kind: EngineKind) {
        guard installProgress == nil else { return }
        installError = nil
        installProgress = ModelInstallProgress(engine: kind, fraction: 0.01, statusText: "Preparing Core ML download...")

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.aneEngine.installModel(kind) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.installProgress = progress
                    }
                }
                self.store.preferences.selectedEngine = kind
                try? await self.aneEngine.prewarm(kind: kind)
                await self.refreshSiliconTelemetry()
                try? await Task.sleep(for: .milliseconds(500))
                self.installProgress = nil
            } catch {
                self.installError = error.localizedDescription
                self.installProgress = nil
            }
        }
    }

    public func removeDownloadedEngine(_ kind: EngineKind) {
        Task {
            await aneEngine.deleteInstalledModel(kind)
            if store.preferences.selectedEngine == kind {
                store.preferences.selectedEngine = .appleDictationANE
            }
            await refreshSiliconTelemetry()
        }
    }

    public func evictModelsNow() {
        Task {
            await aneEngine.evictAllModels()
            await refreshSiliconTelemetry()
        }
    }

    // MARK: - Manual & Retry Controls

    public func refreshMicrophones() {
        availableMicrophones = AudioInputDeviceManager.availableInputs()
    }

    public func syncMeetingDetectionSetting() {
        meetingDetector.isEnabled = store.preferences.enableMeetingDetection
    }

    public func cancelPendingAutoSend() {
        pendingAutoSendTask?.cancel()
        pendingAutoSendTask = nil
        dismissHUDCard()
    }

    public func acceptDetectedMeeting() {
        let title = activeDetectedCall?.suggestedTitle ?? "Meeting Notes"
        if let bundle = activeDetectedCall?.bundleID {
            meetingDetector.markDismissed(bundleID: bundle)
        }
        activeDetectedCall = nil
        dismissHUDCard()
        Task {
            await meetings.startMeeting(
                title: title,
                preferredEngine: store.preferences.selectedEngine,
                vocabulary: store.vocabulary
            )
        }
    }

    public func dismissDetectedMeeting() {
        if let bundle = activeDetectedCall?.bundleID {
            meetingDetector.markDismissed(bundleID: bundle)
        }
        activeDetectedCall = nil
        dismissHUDCard()
    }

    private func wireMeetingDetector() {
        meetingDetector.isEnabled = store.preferences.enableMeetingDetection
        meetingDetector.onCallDetected = { [weak self] call in
            guard let self, !self.phase.isRecordingOrBusy, !self.meetings.isRecording else { return }
            self.activeDetectedCall = call
            self.phase = .meetingDetected(platform: call.platformName, title: call.suggestedTitle)
            self.onHUDChange?(true, self.activeContext)
            self.scheduleHUDDismiss(afterMs: 18_000)
        }
    }

    private func wireHardwareAndSleepLifecycle() {
        audioDeviceObserver = AudioDeviceChangeObserver { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshMicrophones()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        let willSleep = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.implicitLearner.stopWatching()
                self.audioDucker.restoreIfMuted()
                if self.phase.isRecordingOrBusy {
                    await self.abortDictation(playSound: false)
                }
            }
        }

        let didWake = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard let self else { return }
                self.refreshMicrophones()
                self.syncShortcutAndPermissions()
            }
        }

        sleepWakeObservers = [willSleep, didWake]
    }

    public func toggleDictationFromUI() {
        switch phase {
        case .idle, .tooQuiet, .cancelled, .unpasted, .sending, .meetingDetected, .committed, .permissionRevoked, .error:
            cancelPendingAutoSend()
            Task { await beginDictation(locked: true) }
        case .listening:
            Task { await commitDictation() }
        case .warmingEngine, .transcribing, .polishing:
            break
        }
    }

    public func cancelActiveDictation() {
        Task { await abortDictation(playSound: true) }
    }

    public func dismissHUDCard() {
        hudDismissTask?.cancel()
        hudDismissTask = nil
        cancelledAudioRecovery = nil
        if !phase.isRecordingOrBusy {
            phase = .idle
            onHUDChange?(false, nil)
        }
    }

    public func copyUnpastedText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        dismissHUDCard()
    }

    /// Recovers and transcribes a dictation cancelled within the 5-second undo window.
    public func undoCancelledDictation() {
        guard let recovery = cancelledAudioRecovery else {
            dismissHUDCard()
            return
        }
        cancelledAudioRecovery = nil
        hudDismissTask?.cancel()
        hudDismissTask = nil
        Task {
            await transcribeAndDeliver(
                samples16k: recovery.samples,
                durationSec: recovery.duration,
                context: recovery.context,
                reuse: nil,
                runner: nil
            )
        }
    }

    /// Re-runs an archived vault recording through the currently selected ANE engine and active style!
    public func retryHistoryRecord(_ record: HistoryRecord) {
        guard let vaultFile = record.vaultAudioFile else { return }
        Task {
            guard let samples = await AudioVault.shared.loadSamples(filename: vaultFile) else { return }
            let chosenEngine = effectiveEngine()
            let hotwords = store.vocabulary.map(\.replacement)
            let style = store.resolveStyle(for: record.appBundleID)
            let context = ActiveAppContext(appName: record.appName, bundleID: record.appBundleID)

            do {
                let rawText: String
                let asrMs: Int
                if chosenEngine.requiresDownload {
                    let res = try await aneEngine.transcribeParakeet(samples16k: samples, kind: chosenEngine, hotwords: hotwords)
                    rawText = res.rawText
                    asrMs = res.latencyMs
                } else {
                    let t0 = ProcessInfo.processInfo.systemUptime
                    rawText = try await AppleSystemSpeechRunner.transcribeSamples16k(
                        samples,
                        locale: Locale(identifier: store.preferences.localeIdentifier)
                    )
                    asrMs = Int((ProcessInfo.processInfo.systemUptime - t0) * 1000)
                }

                let processed = await intelligence.process(
                    rawASR: rawText,
                    context: context,
                    style: style,
                    vocabulary: store.vocabulary,
                    enableLLMRewrite: store.preferences.enableGuardedAIRewrite,
                    allowCommandMode: false
                )

                guard !processed.displayText.isEmpty,
                      let idx = store.history.firstIndex(where: { $0.id == record.id }) else { return }

                store.history[idx].finalText = processed.displayText
                store.history[idx].rawText = rawText
                store.history[idx].engineName = chosenEngine.title
                store.history[idx].asrLatencyMs = asrMs
                store.history[idx].postLatencyMs = processed.postLatencyMs
                store.history[idx].wordCount = processed.displayText.split(whereSeparator: \.isWhitespace).count
                store.history[idx].status = .completed
                await refreshSiliconTelemetry()
                scheduleMemoryGovernorEviction()
            } catch {
                if let idx = store.history.firstIndex(where: { $0.id == record.id }) {
                    store.history[idx].status = .failed(error.localizedDescription)
                }
            }
        }
    }

    public func submitHistoryEdit(record: HistoryRecord, editedText: String) {
        if let learned = store.applyUserCorrection(recordID: record.id, correctedText: editedText) {
            learningDB?.recordObservation(
                heard: learned.spoken,
                intended: learned.replacement,
                category: .learned,
                appBundleID: record.appBundleID,
                explicit: true,
                strongProperNounMatch: true
            )
            learningDB?.logDictationMetrics(wordsDictated: 0, correctionsCount: 1, bundleID: record.appBundleID)
            refreshLearningMetrics()
            showLearnedBanner(learned)
        }
    }

    public func addDictionaryTerm(heard: String, intended: String, category: VocabularyCategory = .learned, appBundleID: String = "") {
        let cleanHeard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIntended = intended.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHeard.isEmpty, !cleanIntended.isEmpty else { return }

        if let idx = store.vocabulary.firstIndex(where: { $0.spoken.caseInsensitiveCompare(cleanHeard) == .orderedSame }) {
            store.vocabulary[idx].replacement = cleanIntended
            store.vocabulary[idx].useCount += 1
        } else {
            store.vocabulary.insert(
                VocabularyEntry(spoken: cleanHeard, replacement: cleanIntended, category: category, useCount: 1),
                at: 0
            )
        }

        learningDB?.recordObservation(
            heard: cleanHeard,
            intended: cleanIntended,
            category: category,
            appBundleID: appBundleID,
            explicit: true,
            strongProperNounMatch: true
        )
        refreshLearningMetrics()
        showLearnedBanner(VocabularyEntry(spoken: cleanHeard, replacement: cleanIntended, category: category))
    }

    public func approveSuggestion(_ row: LearnedVocabularyRow) {
        learningDB?.promote(id: row.id)
        addDictionaryTerm(heard: row.heard, intended: row.intended, category: .learned)
        refreshLearningMetrics()
    }

    public func dismissSuggestion(_ row: LearnedVocabularyRow) {
        learningDB?.delete(id: row.id)
        refreshLearningMetrics()
    }

    public func importContactsIntoVocabulary() {
        contactsImportStatus = "Reading Contacts locally..."
        Task {
            let result = await ContactsVocabularySeeder.importContactNames()
            if result.authorizationDenied {
                contactsImportStatus = "Contacts access denied. Enable in System Settings → Privacy → Contacts."
                return
            }
            var added = 0
            for name in result.importedNames {
                if !store.vocabulary.contains(where: { $0.replacement.caseInsensitiveCompare(name) == .orderedSame }) {
                    store.vocabulary.append(VocabularyEntry(spoken: name.lowercased(), replacement: name, category: .name))
                    learningDB?.recordObservation(heard: name.lowercased(), intended: name, category: .name, explicit: true)
                    added += 1
                }
            }
            refreshLearningMetrics()
            contactsImportStatus = added > 0
                ? "Imported \(added) names from Contacts locally."
                : "Contacts already synced (\(result.importedNames.count) names checked)."
        }
    }

    public func refreshLearningMetrics() {
        guard let db = learningDB else { return }
        learningAnalytics = db.fetchAnalytics(lastDays: 30)
        pendingSuggestions = db.fetchPendingSuggestions()
    }

    private func seedSQLiteIfEmpty() {
        guard let db = learningDB, db.fetchAllTerms().isEmpty else { return }
        for entry in store.vocabulary {
            db.recordObservation(
                heard: entry.spoken,
                intended: entry.replacement,
                category: entry.category,
                explicit: true
            )
        }
    }

    private func showLearnedBanner(_ entry: VocabularyEntry) {
        lastLearnedBanner = entry
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            if self?.lastLearnedBanner?.id == entry.id {
                self?.lastLearnedBanner = nil
            }
        }
    }

    // MARK: - Core Dictation State Machine

    private func wireShortcutMonitor() {
        shortcutMonitor.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .holdBegan:
                Task { await self.beginDictation(locked: false) }
            case .holdEnded:
                Task { await self.commitDictation() }
            case .lockToggledOn:
                Task { await self.beginDictation(locked: true) }
            case .lockToggledOff:
                Task { await self.commitDictation() }
            case .cancelled:
                Task { await self.abortDictation(playSound: true) }
            }
        }
    }

    private func beginDictation(locked: Bool) async {
        guard !phase.isRecordingOrBusy else { return }

        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        hudDismissTask?.cancel()
        hudDismissTask = nil
        elapsedTimerTask?.cancel()
        elapsedTimerTask = nil
        progressivePreviewTask?.cancel()
        progressivePreviewTask = nil
        progressiveReuseContext = nil
        recordingElapsedSeconds = 0

        permissions.refresh()
        if !permissions.microphoneGranted {
            let granted = await permissions.requestMicrophone()
            guard granted else {
                presentPermissionRevoked(
                    message: "Microphone access is turned off",
                    anchor: "Privacy_Microphone"
                )
                return
            }
        }
        implicitLearner.stopWatching()

        // 1. Harvest frontmost app, selected text, caret coordinates, preceding char, & code symbols (< 3ms)
        let context = AXContextHarvester.capture()
        let style = store.resolveStyle(for: context.bundleID)
        self.activeContext = context
        self.activeStyleName = style.name
        self.streamingPreview = ""
        self.liveTranscript = LiveTranscriptParts()
        self.wordAgreement.reset()
        self.cancelledAudioRecovery = nil
        self.spectrumBands = Array(repeating: 0.04, count: BarkSpectrumAnalyzer.bandCount)
        self.rmsEnergy = 0
        self.pendingCommitAfterWarmup = false

        let chosenEngine = effectiveEngine()
        let commandReady = store.preferences.enableCommandMode && context.hasSelectionForCommandMode

        phase = .warmingEngine
        onHUDChange?(true, context)

        // Pre-warm Parakeet ANE asynchronously while opening microphone immediately so ZERO speech is clipped!
        if chosenEngine.requiresDownload {
            Task {
                try? await aneEngine.prewarm(kind: chosenEngine)
            }
        }

        do {
            if !chosenEngine.requiresDownload {
                let locale = Locale(identifier: store.preferences.localeIdentifier)
                let runner = try await AppleSystemSpeechRunner.start(
                    useDictationPunctuation: chosenEngine == .appleDictationANE,
                    locale: locale
                ) { [weak self] partial in
                    Task { @MainActor [weak self] in
                        self?.streamingPreview = partial
                        self?.liveTranscript = LiveTranscriptParts(confirmed: "", hypothesis: partial)
                    }
                }
                self.systemSpeechRunner = runner

                try audioCapture.start(
                    inputDeviceUID: store.preferences.selectedMicrophoneUID,
                    analyzerStreamFormat: runner.analyzerFormat,
                    onTelemetry: { [weak self] frame in
                        Task { @MainActor [weak self] in
                            self?.spectrumBands = frame.bands
                            self?.rmsEnergy = frame.rmsLevel
                        }
                    },
                    onAnalyzerBuffer: { buffer in
                        runner.feed(buffer)
                    }
                )
            } else {
                try audioCapture.start(
                    inputDeviceUID: store.preferences.selectedMicrophoneUID,
                    analyzerStreamFormat: nil,
                    onTelemetry: { [weak self] frame in
                        Task { @MainActor [weak self] in
                            self?.spectrumBands = frame.bands
                            self?.rmsEnergy = frame.rmsLevel
                        }
                    }
                )
            }

            recordingBeganUptime = ProcessInfo.processInfo.systemUptime
            recordingElapsedSeconds = 0
            phase = .listening(locked: locked, isCommandMode: commandReady)

            if pendingCommitAfterWarmup {
                pendingCommitAfterWarmup = false
                await commitDictation()
                return
            }

            elapsedTimerTask?.cancel()
            elapsedTimerTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, !Task.isCancelled, case .listening = self.phase else { break }
                    self.recordingElapsedSeconds = ProcessInfo.processInfo.systemUptime - self.recordingBeganUptime
                }
            }

            if store.preferences.muteSystemAudioWhileDictating {
                audioDucker.engageMuteIfNeeded()
            }

            if store.preferences.enableAcousticFoley {
                AcousticFoleyEngine.shared.playEngage()
            }

            // Live Progressive ANE Pre-Decoding (Aqua-Voice-class instant release + live Parakeet HUD streaming!)
            if chosenEngine.requiresDownload && store.preferences.enableLiveProgressiveANE {
                let reuse = BatchWindowReuseContext(maximumEntries: 16)
                self.progressiveReuseContext = reuse
                let vocabSnapshot = store.vocabulary
                let hotwordsSnapshot = vocabSnapshot.map(\.replacement) + context.harvestedIdentifiers
                let aneRef = self.aneEngine
                let captureRef = self.audioCapture
                let intelRef = self.intelligence

                progressivePreviewTask = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(950))
                        guard let self, !Task.isCancelled, case .listening = self.phase else { break }
                        let snap = captureRef.snapshotSamples16k()
                        guard snap.count >= 16_000 else { continue }
                        if let res = try? await aneRef.transcribeParakeet(
                            samples16k: snap,
                            kind: chosenEngine,
                            hotwords: hotwordsSnapshot,
                            reuseContext: reuse,
                            applyWhisperAGC: false,
                            useAcousticBooster: false,
                            isLivePreview: true
                        ), !Task.isCancelled, case .listening = self.phase {
                            if !res.timedWords.isEmpty {
                                let parts = self.wordAgreement.ingest(res.timedWords, passConfidence: res.averageConfidence)
                                let cleanConfirmed = parts.confirmed.isEmpty ? "" : intelRef.deterministicStage(raw: parts.confirmed, vocabulary: vocabSnapshot)
                                let cleanHyp = parts.hypothesis.isEmpty ? "" : intelRef.deterministicStage(raw: parts.hypothesis, vocabulary: vocabSnapshot)
                                let merged = LiveTranscriptParts(confirmed: cleanConfirmed, hypothesis: cleanHyp)
                                if !merged.isEmpty {
                                    self.liveTranscript = merged
                                    self.streamingPreview = merged.combined
                                }
                            } else {
                                let cleanPreview = intelRef.deterministicStage(raw: res.rawText, vocabulary: vocabSnapshot)
                                if !cleanPreview.isEmpty {
                                    self.liveTranscript = LiveTranscriptParts(confirmed: "", hypothesis: cleanPreview)
                                    self.streamingPreview = cleanPreview
                                }
                            }
                        }
                    }
                }
            }
        } catch {
            audioDucker.restoreIfMuted()
            audioCapture.stop()
            shortcutMonitor.resetInternalState()
            presentTransientError(error.localizedDescription)
        }
    }

    private func commitDictation() async {
        if case .warmingEngine = phase {
            pendingCommitAfterWarmup = true
            return
        }
        guard case .listening = phase else { return }
        pendingCommitAfterWarmup = false

        elapsedTimerTask?.cancel()
        elapsedTimerTask = nil
        progressivePreviewTask?.cancel()
        progressivePreviewTask = nil
        let reuse = progressiveReuseContext
        progressiveReuseContext = nil
        let releaseCap = store.preferences.memoryPolicy == .zeroIdle
        let samples16k = audioCapture.stop(releaseCapacity: releaseCap)
        audioDucker.restoreIfMuted()
        let durationSec = max(0.1, ProcessInfo.processInfo.systemUptime - recordingBeganUptime)

        if store.preferences.enableAcousticFoley {
            AcousticFoleyEngine.shared.playCommit()
        }

        let context = activeContext ?? ActiveAppContext(appName: "macOS", bundleID: "")
        let runner = systemSpeechRunner
        systemSpeechRunner = nil

        await transcribeAndDeliver(
            samples16k: samples16k,
            durationSec: durationSec,
            context: context,
            reuse: reuse,
            runner: runner
        )
    }

    private func transcribeAndDeliver(
        samples16k: ContiguousArray<Float>,
        durationSec: TimeInterval,
        context: ActiveAppContext,
        reuse: BatchWindowReuseContext?,
        runner: AppleSystemSpeechRunner?
    ) async {
        phase = .transcribing
        onHUDChange?(true, context)

        let recordID = UUID()
        let chosenEngine = effectiveEngine()
        let style = store.resolveStyle(for: context.bundleID)

        let vaultTask: Task<String?, Never>? = store.preferences.keepHistory
            ? Task { await AudioVault.shared.archive(id: recordID, samples16k: samples16k) }
            : nil

        do {
            let rawText: String
            let asrMs: Int
            let rtfx: Double
            let lowConfidenceWords: [TranscriberConfidenceWord]

            if chosenEngine.requiresDownload {
                let rankedFromDB = learningDB?.topBiasingTerms(forApp: context.bundleID, limit: 32).map(\.intended) ?? []
                var hotwords = rankedFromDB.isEmpty ? Array(store.vocabulary.prefix(32).map(\.replacement)) : rankedFromDB
                hotwords.append(contentsOf: context.harvestedIdentifiers)

                let res = try await aneEngine.transcribeParakeet(
                    samples16k: samples16k,
                    kind: chosenEngine,
                    hotwords: hotwords,
                    reuseContext: reuse,
                    applyWhisperAGC: store.preferences.enableWhisperAutoGain,
                    useAcousticBooster: store.preferences.useAcousticPhraseBooster,
                    isLivePreview: false
                )
                rawText = res.rawText
                asrMs = res.latencyMs
                rtfx = res.rtfx
                lowConfidenceWords = res.lowConfidenceWords
            } else if let runner {
                let t0 = ProcessInfo.processInfo.systemUptime
                rawText = try await runner.finish()
                asrMs = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))
                rtfx = durationSec / max(Double(asrMs) / 1000.0, 0.001)
                lowConfidenceWords = []
            } else if !samples16k.isEmpty {
                let t0 = ProcessInfo.processInfo.systemUptime
                rawText = try await AppleSystemSpeechRunner.transcribeSamples16k(
                    samples16k,
                    locale: Locale(identifier: store.preferences.localeIdentifier)
                )
                asrMs = max(1, Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))
                rtfx = durationSec / max(Double(asrMs) / 1000.0, 0.001)
                lowConfidenceWords = []
            } else {
                rawText = ""
                asrMs = 0
                rtfx = 0
                lowConfidenceWords = []
            }

            if let dictTerm = TranscriptIntelligenceEngine.extractDictionaryAddCommand(rawText) {
                addDictionaryTerm(heard: dictTerm.lowercased(), intended: dictTerm, category: .learned, appBundleID: context.bundleID)
                phase = .committed(preview: "Added \"\(dictTerm)\" to dictionary", wpm: 0, lowConfidenceWords: [])
                streamingPreview = ""
                liveTranscript = LiveTranscriptParts()
                scheduleHUDDismiss(afterMs: 1400)
                await refreshSiliconTelemetry()
                scheduleMemoryGovernorEviction()
                return
            }

            phase = .polishing
            let processed = await intelligence.process(
                rawASR: rawText,
                context: context,
                style: style,
                vocabulary: store.vocabulary,
                enableLLMRewrite: store.preferences.enableGuardedAIRewrite,
                allowCommandMode: store.preferences.enableCommandMode
            )

            let vaultFile = await vaultTask?.value

            if !processed.textToInsert.isEmpty {
                var deliveredViaPaste = true
                let isOwnAppFrontmost = context.bundleID == Bundle.main.bundleIdentifier
                let hasOtherTextFieldFocused = isOwnAppFrontmost && !isSandboxFocused && (NSApp.keyWindow?.firstResponder is NSTextView)
                if isOwnAppFrontmost && !hasOtherTextFieldFocused {
                    let joiner = sandboxText.isEmpty || sandboxText.hasSuffix(" ") || sandboxText.hasSuffix("\n") ? "" : " "
                    sandboxText += joiner + processed.displayText
                } else if !permissions.accessibilityGranted {
                    // Never fail silently: copy to clipboard and show Unpasted recovery card!
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(processed.displayText, forType: .string)
                    deliveredViaPaste = false
                } else {
                    await pasteEngine.paste(
                        text: processed.textToInsert,
                        preferDirectAX: store.preferences.preferDirectAXInsert,
                        preserveClipboard: store.preferences.preserveClipboard
                    )
                }

                let words = processed.displayText.split(whereSeparator: \.isWhitespace).count
                let rtfText = rtfx >= 10 ? String(format: "%.0fx RTF", rtfx) : "Live ANE"
                lastTelemetryBadge = "ANE \(asrMs)ms · Post \(processed.postLatencyMs)ms · \(rtfText) · 0% GPU"

                let record = HistoryRecord(
                    id: recordID,
                    finalText: processed.displayText,
                    rawText: rawText,
                    appName: context.appName,
                    appBundleID: context.bundleID,
                    styleName: style.name,
                    engineName: chosenEngine.title,
                    durationSeconds: durationSec,
                    asrLatencyMs: asrMs,
                    postLatencyMs: processed.postLatencyMs,
                    wordCount: words,
                    vaultAudioFile: vaultFile,
                    status: .completed,
                    wasCommandMode: processed.wasCommandMode
                )
                store.recordHistory(record)
                learningDB?.logDictationMetrics(wordsDictated: words, correctionsCount: 0, bundleID: context.bundleID)
                refreshLearningMetrics()

                if deliveredViaPaste,
                   store.preferences.enableImplicitAXLearning,
                   !processed.wasCommandMode,
                   context.bundleID != Bundle.main.bundleIdentifier {
                    let blocked = Set(store.preferences.blockedBundleIDs)
                    implicitLearner.beginWatching(
                        insertedText: processed.displayText,
                        bundleID: context.bundleID,
                        blockedBundleIDs: blocked
                    ) { [weak self] pairs, bundle in
                        guard let self else { return }
                        for pair in pairs {
                            let strongSingleHit = pair.looksLikeJargonOrProperNoun && pair.phoneticScore >= 0.78
                            let row = self.learningDB?.recordObservation(
                                heard: pair.heard,
                                intended: pair.intended,
                                category: .learned,
                                appBundleID: bundle,
                                explicit: false,
                                strongProperNounMatch: strongSingleHit
                            )
                            self.learningDB?.logDictationMetrics(wordsDictated: 0, correctionsCount: 1, bundleID: bundle)
                            if let row, row.isPromoted {
                                self.addDictionaryTerm(heard: row.heard, intended: row.intended, category: .learned, appBundleID: bundle)
                            }
                        }
                        self.refreshLearningMetrics()
                    }
                }

                streamingPreview = ""
                liveTranscript = LiveTranscriptParts()

                if deliveredViaPaste {
                    let shiftHeld = NSEvent.modifierFlags.contains(.shift)
                    let shouldAutoSend = store.preferences.enableAutoSendReturn
                        && !shiftHeld
                        && !processed.wasCommandMode
                        && store.preferences.autoSendBundleIDs.contains(context.bundleID)

                    if shouldAutoSend {
                        phase = .sending(appName: context.appName)
                        pendingAutoSendTask?.cancel()
                        pendingAutoSendTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(1500))
                            guard let self, !Task.isCancelled else { return }
                            if case .sending = self.phase {
                                self.pasteEngine.synthesizeReturn()
                                self.phase = .committed(preview: processed.displayText, wpm: record.wordsPerMinute, lowConfidenceWords: [])
                                self.scheduleHUDDismiss(afterMs: 850)
                            }
                            self.pendingAutoSendTask = nil
                        }
                    } else {
                        phase = .committed(
                            preview: processed.displayText,
                            wpm: record.wordsPerMinute,
                            lowConfidenceWords: lowConfidenceWords
                        )
                        scheduleHUDDismiss(afterMs: lowConfidenceWords.isEmpty ? 950 : 3200)
                    }
                } else {
                    phase = .unpasted(text: processed.displayText)
                    scheduleHUDDismiss(afterMs: 5500)
                }
            } else {
                phase = .tooQuiet
                streamingPreview = ""
                liveTranscript = LiveTranscriptParts()
                scheduleHUDDismiss(afterMs: 1800)
            }

            await refreshSiliconTelemetry()
            scheduleMemoryGovernorEviction()
        } catch {
            systemSpeechRunner = nil
            let vaultFile = await vaultTask?.value
            if samples16k.count >= 4000 {
                store.recordHistory(HistoryRecord(
                    id: recordID,
                    finalText: "",
                    rawText: "",
                    appName: context.appName,
                    appBundleID: context.bundleID,
                    styleName: style.name,
                    engineName: chosenEngine.title,
                    durationSeconds: durationSec,
                    asrLatencyMs: 0,
                    postLatencyMs: 0,
                    wordCount: 0,
                    vaultAudioFile: vaultFile,
                    status: .failed(error.localizedDescription),
                    wasCommandMode: false
                ))
            }
            shortcutMonitor.resetInternalState()
            presentTransientError(error.localizedDescription)
        }
    }

    private func abortDictation(playSound: Bool) async {
        elapsedTimerTask?.cancel()
        elapsedTimerTask = nil
        progressivePreviewTask?.cancel()
        progressivePreviewTask = nil
        progressiveReuseContext = nil
        hudDismissTask?.cancel()
        hudDismissTask = nil
        let elapsed = max(0.1, ProcessInfo.processInfo.systemUptime - recordingBeganUptime)
        recordingElapsedSeconds = 0
        let capturedSamples = audioCapture.stop(releaseCapacity: store.preferences.memoryPolicy == .zeroIdle)
        audioDucker.restoreIfMuted()
        if let runner = systemSpeechRunner {
            systemSpeechRunner = nil
            await runner.cancel()
        }
        if playSound, store.preferences.enableAcousticFoley {
            AcousticFoleyEngine.shared.playCancel()
        }
        streamingPreview = ""
        liveTranscript = LiveTranscriptParts()
        rmsEnergy = 0
        shortcutMonitor.resetInternalState()

        // 5-second Cancel Undo safety net if >= 0.6s of voice was recorded
        if capturedSamples.count >= 9_600 {
            let ctx = activeContext ?? ActiveAppContext(appName: "macOS", bundleID: "")
            cancelledAudioRecovery = (capturedSamples, elapsed, ctx)
            phase = .cancelled(canUndo: true)
            onHUDChange?(true, ctx)
            scheduleHUDDismiss(afterMs: 5000)
        } else {
            cancelledAudioRecovery = nil
            phase = .idle
            onHUDChange?(false, nil)
        }

        await refreshSiliconTelemetry()
        scheduleMemoryGovernorEviction()
    }

    private func effectiveEngine() -> EngineKind {
        let preferred = store.preferences.selectedEngine
        if preferred.requiresDownload && !aneEngine.isModelInstalled(preferred) {
            for candidate in [EngineKind.parakeetUltraANE, .parakeetV3ANE, .parakeetV2ANE, .parakeet110mANE] {
                if aneEngine.isModelInstalled(candidate) {
                    store.preferences.selectedEngine = candidate
                    return candidate
                }
            }
            return .appleDictationANE
        }
        return preferred
    }

    private func presentPermissionRevoked(message: String, anchor: String) {
        phase = .permissionRevoked(message: message, settingsAnchor: anchor)
        onHUDChange?(true, activeContext)
        scheduleHUDDismiss(afterMs: 6000)
    }

    private func scheduleHUDDismiss(afterMs: Int) {
        hudDismissTask?.cancel()
        hudDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(afterMs))
            guard let self, !Task.isCancelled else { return }
            if !self.phase.isRecordingOrBusy {
                self.cancelledAudioRecovery = nil
                self.phase = .idle
                self.onHUDChange?(false, nil)
            }
        }
    }

    private func presentTransientError(_ message: String) {
        phase = .error(message)
        onHUDChange?(true, activeContext)
        scheduleHUDDismiss(afterMs: 3500)
    }

    private func scheduleMemoryGovernorEviction() {
        idleEvictionTask?.cancel()
        guard let seconds = store.preferences.memoryPolicy.idleSeconds else { return }
        idleEvictionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, !self.phase.isRecordingOrBusy, !self.meetings.isRecording else {
                return
            }
            await self.aneEngine.evictAllModels()
            await self.refreshSiliconTelemetry()
        }
    }

    private func startPermissionWatcher() {
        guard !permissions.coreDictationReady else { return }
        permissionPollTask?.cancel()
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.0))
                guard let self else { break }
                let wasTrusted = self.permissions.accessibilityGranted
                self.permissions.refresh()
                if self.permissions.accessibilityGranted && (!wasTrusted || !self.shortcutMonitor.isActive) {
                    self.shortcutTapRunning = self.shortcutMonitor.start()
                }
                // Stop polling immediately once core permissions are granted -> 0 idle wakeups/sec
                if self.permissions.coreDictationReady {
                    break
                }
            }
        }
    }
}
