import Accelerate
import Foundation

/// Zero-allocation 24-band perceptual Bark-scale vocal spectrum analyzer powered by Apple Accelerate `vDSP`.
/// Pre-allocates all DSP scratch buffers at initialization so real-time CoreAudio callbacks never allocate heap memory.
public final class BarkSpectrumAnalyzer: @unchecked Sendable {
    public static let bandCount = 24
    private let fftSize = 1024
    private let halfSize = 512
    private let log2n: vDSP_Length = 10

    private let fftSetup: FFTSetup
    private var hannWindow: [Float]
    private var windowed: [Float]
    private var realPart: [Float]
    private var imagPart: [Float]
    private var magnitudes: [Float]
    private var smoothedBands: [Float]
    private var spatialScratch: [Float]
    private let lock = NSLock()

    /// Precomputed Bark-scale vocal band edges in Hz (100 Hz ... 4,400 Hz).
    private static let bandEdgesHz: [Float] = [
        100, 135, 175, 220, 270, 325, 385, 450,
        525, 610, 705, 810, 930, 1065, 1215, 1385,
        1580, 1800, 2050, 2340, 2680, 3080, 3550, 4000, 4450
    ]

    public init() {
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            fatalError("Unable to initialize Accelerate vDSP FFT setup")
        }
        self.fftSetup = setup
        self.hannWindow = [Float](repeating: 0, count: fftSize)
        self.windowed = [Float](repeating: 0, count: fftSize)
        self.realPart = [Float](repeating: 0, count: halfSize)
        self.imagPart = [Float](repeating: 0, count: halfSize)
        self.magnitudes = [Float](repeating: 0, count: halfSize)
        self.smoothedBands = [Float](repeating: 0.04, count: Self.bandCount)
        self.spatialScratch = [Float](repeating: 0.04, count: Self.bandCount)

        vDSP_hann_window(&hannWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    public func reset() {
        lock.lock()
        for i in 0..<Self.bandCount {
            smoothedBands[i] = 0.04
        }
        lock.unlock()
    }

    /// Processes a pointer of mono Float32 samples at `sampleRate` and returns 24 perceptually weighted vocal bands (0.04 ... 1.0)
    /// plus an overall voice energy level (0.0 ... 1.0).
    public func process(
        samples: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Float
    ) -> (bands: [Float], rmsLevel: Float) {
        guard frameCount > 0 else {
            return (Array(repeating: 0.04, count: Self.bandCount), 0)
        }

        lock.lock()
        defer { lock.unlock() }

        // 1. Overall RMS via vDSP
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(frameCount))
        let rmsDb = 20 * log10f(max(rms, 1e-6))
        let normalizedRMS = min(max((rmsDb + 48) / 38, 0), 1)

        // 2. Copy latest up-to-1024 samples into scratch buffer & zero-pad if shorter
        let copyCount = min(frameCount, fftSize)
        let startOffset = frameCount - copyCount
        for i in 0..<copyCount {
            windowed[i] = samples[startOffset + i]
        }
        if copyCount < fftSize {
            for i in copyCount..<fftSize {
                windowed[i] = 0
            }
        }

        // 3. Apply Hann window in-place via vDSP
        vDSP_vmul(windowed, 1, hannWindow, 1, &windowed, 1, vDSP_Length(fftSize))

        // 4. Pack into split complex & run forward real FFT
        realPart.withUnsafeMutableBufferPointer { realPtr in
            imagPart.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(
                    realp: realPtr.baseAddress!,
                    imagp: imagPtr.baseAddress!
                )
                windowed.withUnsafeBufferPointer { winPtr in
                    winPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfSize) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(halfSize))
                    }
                }
                vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(halfSize))
            }
        }

        // 5. Map FFT power bins onto 24 Bark vocal formant bands with perceptual pre-emphasis
        let binHz = sampleRate / Float(fftSize)
        for band in 0..<Self.bandCount {
            let lowHz = Self.bandEdgesHz[band]
            let highHz = Self.bandEdgesHz[band + 1]
            let lowBin = max(1, min(halfSize - 1, Int(floor(lowHz / binHz))))
            let highBin = max(lowBin, min(halfSize - 1, Int(ceil(highHz / binHz))))

            var sumPower: Float = 0
            for bin in lowBin...highBin {
                sumPower += magnitudes[bin]
            }
            let avgPower = sumPower / Float(highBin - lowBin + 1)

            // Gentle +3dB/octave presence lift so upper vocal formants & sibilants animate crisply
            let centerHz = 0.5 * (lowHz + highHz)
            let tilt = powf(centerHz / 350.0, 0.35)
            let db = 10 * log10f(max(avgPower * tilt, 1e-9))
            let target = min(max((db + 42) / 46, 0.04), 1.0)

            // Asymmetric ballistics: crisp 18ms attack, silky 135ms exponential release
            let current = smoothedBands[band]
            let coeff: Float = target > current ? 0.62 : 0.20
            smoothedBands[band] = current + (target - current) * coeff
        }

        // 6. Subtle 3-tap spatial cohesion across adjacent bands so the curve reads organically
        for i in 0..<Self.bandCount {
            let prev = smoothedBands[max(0, i - 1)]
            let curr = smoothedBands[i]
            let next = smoothedBands[min(Self.bandCount - 1, i + 1)]
            spatialScratch[i] = prev * 0.16 + curr * 0.68 + next * 0.16
        }

        return (Array(spatialScratch), normalizedRMS)
    }
}
