import Accelerate
@preconcurrency import AVFAudio
import CoreMedia
import Foundation
import FoundationModels
@preconcurrency import ScreenCaptureKit

@Generable
struct MeetingSynthesisSchema {
    @Guide(description: "Concise 2-4 sentence executive summary of the meeting discussion.")
    var summary: String

    @Guide(description: "Concrete next steps and action items with owners when mentioned.")
    var actionItems: [String]

    @Guide(description: "Key technical, product, or business decisions agreed upon.")
    var keyDecisions: [String]
}

/// Captures dual-channel local meeting audio ("Me" from microphone + "Them" from system audio via ScreenCaptureKit)
/// with zero cloud bots, transcribes segments on the Apple Neural Engine, and runs local `@Generable` synthesis + cited Q&A.
@Observable
@MainActor
public final class MeetingSessionController {
    public private(set) var isRecording = false
    public private(set) var activeMeeting: MeetingRecord?
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var isSynthesizing = false
    public private(set) var isAnsweringQuestion = false
    public private(set) var statusBanner: String?

    private let aneEngine: ANEEngineManager
    private let intelligence = TranscriptIntelligenceEngine()
    private let accumulator = DualChannelAudioAccumulator()

    private var micEngine: AVAudioEngine?
    private var scStream: SCStream?
    private var scOutput: SystemAudioStreamOutput?
    private var chunkTimerTask: Task<Void, Never>?
    private var startTimeUptime: TimeInterval = 0

    public init(aneEngine: ANEEngineManager) {
        self.aneEngine = aneEngine
    }

    public func startMeeting(title: String, preferredEngine: EngineKind, vocabulary: [VocabularyEntry]) async {
        guard !isRecording else { return }
        statusBanner = nil

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = MeetingRecord(
            title: trimmedTitle.isEmpty ? "Meeting · \(Self.defaultTimestampTitle())" : trimmedTitle
        )
        self.activeMeeting = record
        self.elapsedSeconds = 0
        self.startTimeUptime = ProcessInfo.processInfo.systemUptime
        accumulator.reset()

        // 1. Start Microphone tap ("Me")
        do {
            try startMicrophoneTap()
        } catch {
            statusBanner = "Microphone unavailable: \(error.localizedDescription)"
            self.activeMeeting = nil
            return
        }

        // 2. Start System Audio tap ("Them") via ScreenCaptureKit audio-only config (graceful if permission not yet granted)
        await startSystemAudioTapIfPermitted()

        self.isRecording = true

        // 3. Periodic 6-second neural chunk transcriber
        chunkTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6))
                guard let self, !Task.isCancelled, self.isRecording else { break }
                self.elapsedSeconds = ProcessInfo.processInfo.systemUptime - self.startTimeUptime
                await self.flushPendingAudioChunks(preferredEngine: preferredEngine, vocabulary: vocabulary)
            }
        }
    }

    public func stopAndFinalize(
        preferredEngine: EngineKind,
        vocabulary: [VocabularyEntry]
    ) async -> MeetingRecord? {
        guard isRecording else { return nil }
        isRecording = false

        chunkTimerTask?.cancel()
        chunkTimerTask = nil

        stopMicrophoneTap()
        await stopSystemAudioTap()

        // Flush final trailing speech on both channels
        await flushPendingAudioChunks(preferredEngine: preferredEngine, vocabulary: vocabulary)

        guard var finished = activeMeeting else { return nil }
        finished.durationSeconds = max(1, ProcessInfo.processInfo.systemUptime - startTimeUptime)
        activeMeeting = finished

        if !finished.segments.isEmpty {
            await generateSummary(for: &finished)
        }

        activeMeeting = nil
        elapsedSeconds = 0
        return finished
    }

    public func regenerateSummary(for record: MeetingRecord) async -> MeetingRecord {
        var copy = record
        await generateSummary(for: &copy)
        return copy
    }

    public func askQuestion(_ question: String, on record: MeetingRecord) async -> MeetingQAExchange? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !record.segments.isEmpty else { return nil }

        isAnsweringQuestion = true
        defer { isAnsweringQuestion = false }

        let transcriptContext = Self.formatSegmentsForPrompt(record.segments)

        if TranscriptIntelligenceEngine.isAppleIntelligenceReady {
            let instructions = """
            Answer the user's question based strictly on the provided meeting transcript.
            Cite timestamps in [MM:SS] format whenever referencing what "Me" or "Them" said.
            Be concise, direct, and factual. If the transcript does not contain the answer, state that plainly.
            """
            let prompt = """
            Meeting: \(record.title)
            Transcript:
            \(transcriptContext)

            Question: \(trimmed)
            """
            if let response = try? await LanguageModelSession(instructions: instructions).respond(to: prompt) {
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    return MeetingQAExchange(question: trimmed, answer: text)
                }
            }
        }

        // Deterministic keyword-citation fallback when Apple Intelligence is disabled on the Mac
        let terms = trimmed.lowercased().split(whereSeparator: \.isWhitespace).filter { $0.count >= 3 }
        let matched = record.segments.filter { seg in
            let lower = seg.text.lowercased()
            return terms.contains { lower.contains($0) }
        }.prefix(4)

        let fallbackAnswer: String
        if matched.isEmpty {
            fallbackAnswer = "No matching statements were found in this transcript (enable Apple Intelligence in macOS Settings for neural synthesis)."
        } else {
            fallbackAnswer = matched.map { seg in
                "[\(Self.formatOffset(seg.timestampOffset))] \(seg.speaker.rawValue): \(seg.text)"
            }.joined(separator: "\n")
        }
        return MeetingQAExchange(question: trimmed, answer: fallbackAnswer)
    }

    // MARK: - Private Audio & Neural Helpers

    private func flushPendingAudioChunks(
        preferredEngine: EngineKind,
        vocabulary: [VocabularyEntry]
    ) async {
        let (meChunk, themChunk) = accumulator.drainChunks()
        let currentOffset = max(0, ProcessInfo.processInfo.systemUptime - startTimeUptime - 6.0)

        if meChunk.count >= 4800, !Self.isSilent(meChunk) {
            if let text = await transcribeChunk(meChunk, engine: preferredEngine, vocabulary: vocabulary),
               !text.isEmpty {
                activeMeeting?.segments.append(
                    MeetingSegment(speaker: .me, timestampOffset: currentOffset, text: text)
                )
            }
        }

        if themChunk.count >= 4800, !Self.isSilent(themChunk) {
            if let text = await transcribeChunk(themChunk, engine: preferredEngine, vocabulary: vocabulary),
               !text.isEmpty {
                activeMeeting?.segments.append(
                    MeetingSegment(speaker: .them, timestampOffset: currentOffset, text: text)
                )
            }
        }
    }

    private func transcribeChunk(
        _ samples: ContiguousArray<Float>,
        engine: EngineKind,
        vocabulary: [VocabularyEntry]
    ) async -> String? {
        let hotwords = vocabulary.map(\.replacement)
        let raw: String
        if engine.requiresDownload, aneEngine.isModelInstalled(engine) {
            guard let res = try? await aneEngine.transcribeParakeet(
                samples16k: samples,
                kind: engine,
                hotwords: hotwords
            ) else { return nil }
            raw = res.rawText
        } else if aneEngine.isModelInstalled(.parakeetV3ANE) {
            guard let res = try? await aneEngine.transcribeParakeet(
                samples16k: samples,
                kind: .parakeetV3ANE,
                hotwords: hotwords
            ) else { return nil }
            raw = res.rawText
        } else {
            guard let sys = try? await AppleSystemSpeechRunner.transcribeSamples16k(samples) else {
                return nil
            }
            raw = sys
        }

        let cleaned = intelligence.deterministicStage(raw: raw, vocabulary: vocabulary)
        return cleaned.isEmpty ? nil : cleaned
    }

    private func generateSummary(for record: inout MeetingRecord) async {
        guard !record.segments.isEmpty else { return }
        isSynthesizing = true
        defer { isSynthesizing = false }

        if TranscriptIntelligenceEngine.isAppleIntelligenceReady {
            let transcriptText = Self.formatSegmentsForPrompt(record.segments)
            let instructions = """
            Synthesize clear, high-signal meeting notes from the local transcript between "Me" and "Them".
            Avoid filler and generic corporate language. State concrete facts, owners, and decisions.
            """
            if let res = try? await LanguageModelSession(instructions: instructions).respond(
                to: "Transcript:\n\(transcriptText)",
                generating: MeetingSynthesisSchema.self
            ) {
                record.summary = res.content.summary
                record.actionItems = res.content.actionItems
                record.keyDecisions = res.content.keyDecisions
                return
            }
        }

        // Deterministic local summary fallback
        let totalWords = record.segments.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        record.summary = "Captured \(record.segments.count) dialogue turns (\(totalWords) words) locally on Apple Silicon."
    }

    private func startMicrophoneTap() throws {
        stopMicrophoneTap()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFmt = input.outputFormat(forBus: 0)
        let fmt16k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        let converter = AVAudioConverter(from: inputFmt, to: fmt16k)
        let acc = self.accumulator

        input.installTap(onBus: 0, bufferSize: 2048, format: inputFmt) { buffer, _ in
            guard let converter,
                  let pcm = AudioRingCapture.convert(buffer: buffer, using: converter, to: fmt16k),
                  let ptr = pcm.floatChannelData?[0] else { return }
            acc.appendMic(ptr, count: Int(pcm.frameLength))
        }
        engine.prepare()
        try engine.start()
        self.micEngine = engine
    }

    private func stopMicrophoneTap() {
        guard let engine = micEngine else { return }
        micEngine = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
    }

    private func startSystemAudioTapIfPermitted() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first else { return }

            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 16_000
            config.channelCount = 1
            // Minimize required video stub to 2x2 @ 1fps so GPU usage stays 0.0%
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

            let output = SystemAudioStreamOutput(accumulator: accumulator)
            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: DispatchQueue(label: "com.whisperloom.meeting.sysaudio"))
            try await stream.startCapture()

            self.scOutput = output
            self.scStream = stream
        } catch {
            statusBanner = "Capturing Mic ('Me') only. Grant Screen & System Audio Recording to capture remote participants ('Them')."
        }
    }

    private func stopSystemAudioTap() async {
        if let stream = scStream {
            try? await stream.stopCapture()
        }
        scStream = nil
        scOutput = nil
    }

    private static func isSilent(_ samples: ContiguousArray<Float>) -> Bool {
        var rms: Float = 0
        samples.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            vDSP_rmsqv(base, 1, &rms, vDSP_Length(samples.count))
        }
        return rms < 0.0018
    }

    private static func formatSegmentsForPrompt(_ segments: [MeetingSegment]) -> String {
        // Cap context safely to latest ~14,000 characters for on-device FoundationModels context budget
        let lines = segments.map { seg in
            "[\(formatOffset(seg.timestampOffset))] \(seg.speaker.rawValue): \(seg.text)"
        }
        let joined = lines.joined(separator: "\n")
        if joined.count <= 14_000 { return joined }
        return String(joined.suffix(14_000))
    }

    public nonisolated static func formatOffset(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private static func defaultTimestampTitle() -> String {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: Date())
    }
}

private final class DualChannelAudioAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var micSamples = ContiguousArray<Float>()
    private var sysSamples = ContiguousArray<Float>()

    func reset() {
        lock.lock()
        micSamples.removeAll(keepingCapacity: true)
        sysSamples.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func appendMic(_ ptr: UnsafePointer<Float>, count: Int) {
        lock.lock()
        if micSamples.count + count < 16_000 * 60 {
            micSamples.append(contentsOf: UnsafeBufferPointer(start: ptr, count: count))
        }
        lock.unlock()
    }

    func appendSystem(_ ptr: UnsafePointer<Float>, count: Int) {
        lock.lock()
        if sysSamples.count + count < 16_000 * 60 {
            sysSamples.append(contentsOf: UnsafeBufferPointer(start: ptr, count: count))
        }
        lock.unlock()
    }

    func drainChunks() -> (me: ContiguousArray<Float>, them: ContiguousArray<Float>) {
        lock.lock()
        let me = micSamples
        let them = sysSamples
        micSamples.removeAll(keepingCapacity: true)
        sysSamples.removeAll(keepingCapacity: true)
        lock.unlock()
        return (me, them)
    }
}

private final class SystemAudioStreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private let accumulator: DualChannelAudioAccumulator

    init(accumulator: DualChannelAudioAccumulator) {
        self.accumulator = accumulator
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .audio, sampleBuffer.isValid else { return }
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee else {
            return
        }

        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
        )

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr,
              let data = audioBufferList.mBuffers.mData else { return }

        let byteCount = Int(audioBufferList.mBuffers.mDataByteSize)
        if asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
            let floatCount = byteCount / MemoryLayout<Float>.size
            let floatPtr = data.assumingMemoryBound(to: Float.self)
            accumulator.appendSystem(floatPtr, count: floatCount)
        }
    }
}
