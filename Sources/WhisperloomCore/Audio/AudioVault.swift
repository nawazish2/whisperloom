@preconcurrency import AVFAudio
import Foundation

/// Local 7-day recoverable audio vault so failed or interrupted dictations are never lost
/// and can be re-transcribed offline with any engine or style.
public actor AudioVault {
    public static let shared = AudioVault()

    private let vaultDirectory: URL
    private let retentionDays: Int = 7

    public init(directoryOverride: URL? = nil) {
        if let directoryOverride {
            self.vaultDirectory = directoryOverride
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.vaultDirectory = appSupport
                .appendingPathComponent("Whisperloom", isDirectory: true)
                .appendingPathComponent("Vault", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: vaultDirectory, withIntermediateDirectories: true)
    }

    /// Saves 16kHz mono Float32 samples into a compact compressed `.m4a` AAC file (~8 KB/sec) and returns its local filename.
    public func archive(id: UUID, samples16k: ContiguousArray<Float>) -> String? {
        guard samples16k.count >= 1600 else { return nil } // Ignore < 0.1s clicks
        try? FileManager.default.createDirectory(at: vaultDirectory, withIntermediateDirectories: true)

        let filename = "\(id.uuidString).m4a"
        let url = vaultDirectory.appendingPathComponent(filename)

        guard let pcmFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        ),
        let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(samples16k.count)) else {
            return nil
        }

        buffer.frameLength = AVAudioFrameCount(samples16k.count)
        if let dst = buffer.floatChannelData?[0] {
            samples16k.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    memcpy(dst, base, samples16k.count * MemoryLayout<Float>.size)
                }
            }
        }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 24_000
        ]

        do {
            let file = try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            try file.write(from: buffer)
            return filename
        } catch {
            return nil
        }
    }

    /// Loads archived 16kHz mono Float32 samples for re-transcription or playback.
    public func loadSamples(filename: String) -> ContiguousArray<Float>? {
        let url = vaultDirectory.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        do {
            let file = try AVAudioFile(forReading: url)
            let frameCount = AVAudioFrameCount(file.length)
            guard frameCount > 0,
                  let targetFormat = AVAudioFormat(
                    commonFormat: .pcmFormatFloat32,
                    sampleRate: 16_000,
                    channels: 1,
                    interleaved: false
                  ) else { return nil }

            guard let readBuffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount) else {
                return nil
            }
            try file.read(into: readBuffer)

            if file.processingFormat == targetFormat, let ptr = readBuffer.floatChannelData?[0] {
                return ContiguousArray(UnsafeBufferPointer(start: ptr, count: Int(readBuffer.frameLength)))
            }

            guard let converter = AVAudioConverter(from: file.processingFormat, to: targetFormat),
                  let converted = AudioRingCapture.convert(buffer: readBuffer, using: converter, to: targetFormat),
                  let ptr = converted.floatChannelData?[0] else {
                return nil
            }
            return ContiguousArray(UnsafeBufferPointer(start: ptr, count: Int(converted.frameLength)))
        } catch {
            return nil
        }
    }

    public func fileURL(for filename: String) -> URL? {
        let url = vaultDirectory.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func delete(filename: String) {
        let url = vaultDirectory.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
    }

    public func pruneExpired() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: vaultDirectory,
            includingPropertiesForKeys: [.creationDateKey]
        ) else { return }

        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
        for url in urls {
            if let values = try? url.resourceValues(forKeys: [.creationDateKey]),
               let created = values.creationDate,
               created < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }
}
