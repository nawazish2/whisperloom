import AppKit
import QuartzCore
import SwiftUI

public enum WaveformVisualStyle: Sendable {
    /// Studio tape-recorder trace: newest voice loudness enters on the right and flows left with a soft fade.
    case scrollingTrace
    /// 24-band Bark vocal formant spectrum centered symmetrically.
    case spectrum
}

/// High-efficiency Core Animation (`CALayer`) waveform renderer (Spec Section 1 & 8).
/// Updates hardware-composited `CALayer` bars directly on the GPU compositor with zero SwiftUI view redraws.
public final class CoreAnimationWaveformHostView: NSView {
    private var barLayers: [CALayer] = []
    private var traceHistory: [Float] = []
    private let barCount: Int
    private let barWidth: CGFloat
    private let barSpacing: CGFloat
    private var barColor: NSColor
    private var visualStyle: WaveformVisualStyle
    private var reduceMotion: Bool = false

    public init(
        barCount: Int = 24,
        barWidth: CGFloat = 2.2,
        barSpacing: CGFloat = 2.0,
        color: NSColor = .labelColor,
        style: WaveformVisualStyle = .scrollingTrace
    ) {
        self.barCount = barCount
        self.barWidth = barWidth
        self.barSpacing = barSpacing
        self.barColor = color
        self.visualStyle = style
        self.traceHistory = Array(repeating: 0.06, count: barCount)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        guard let root = layer else { return }
        barLayers.forEach { $0.removeFromSuperlayer() }
        barLayers.removeAll(keepingCapacity: true)

        for _ in 0..<barCount {
            let bar = CALayer()
            bar.backgroundColor = barColor.cgColor
            bar.cornerRadius = barWidth * 0.5
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.actions = [
                "bounds": NSNull(),
                "position": NSNull(),
                "opacity": NSNull(),
                "backgroundColor": NSNull()
            ]
            root.addSublayer(bar)
            barLayers.append(bar)
        }
    }

    public override func layout() {
        super.layout()
        renderBars(levels: traceHistory)
    }

    public func updateStyle(color: NSColor, style: WaveformVisualStyle, reduceMotion: Bool) {
        self.barColor = color
        self.visualStyle = style
        self.reduceMotion = reduceMotion
        let cg = color.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers {
            bar.backgroundColor = cg
        }
        CATransaction.commit()
    }

    /// Direct compositor-level update from smoothed audio spectrum bands or RMS loudness (zero SwiftUI frame redraws).
    public func updateLevels(_ bands: [Float], rms: Float = 0) {
        switch visualStyle {
        case .scrollingTrace:
            let peakBand = bands.max() ?? 0
            let sample = max(min(max(rms * 2.8, peakBand), 1.0), 0.05)
            if traceHistory.count != barCount {
                traceHistory = Array(repeating: 0.06, count: barCount)
            }
            traceHistory.removeFirst()
            traceHistory.append(sample)
            renderBars(levels: traceHistory)
        case .spectrum:
            renderBars(levels: bands)
        }
    }

    private func renderBars(levels: [Float]) {
        guard bounds.width > 0, bounds.height > 0, !barLayers.isEmpty else { return }
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
        let startX = max(0, (bounds.width - totalWidth) * 0.5)
        let midY = bounds.height * 0.5
        let centerIdx = Double(barCount - 1) * 0.5

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<barCount {
            let rawLevel: Float = i < levels.count ? levels[i] : 0.06
            let effectiveLevel: Float = reduceMotion ? (round(rawLevel * 4.0) / 4.0) : rawLevel
            let clamped: CGFloat
            let opacity: Float

            switch visualStyle {
            case .scrollingTrace:
                // Non-linear studio loudness curve + soft fade-out on the oldest left edge
                let curved = pow(min(max(CGFloat(effectiveLevel), 0.04), 1.0), 1.35)
                clamped = max(0.08, curved)
                let progressFromLeft = CGFloat(i + 1) / CGFloat(max(barCount, 1))
                let edgeFade = min(1.0, progressFromLeft / 0.30)
                opacity = Float(0.95 * edgeFade * (0.45 + 0.55 * min(clamped * 1.4, 1.0)))
            case .spectrum:
                let dist = abs(Double(i) - centerIdx) / max(centerIdx, 1)
                let taper = CGFloat(1.0 - 0.30 * dist * dist)
                clamped = CGFloat(min(max(effectiveLevel, 0.06), 1.0)) * taper
                opacity = Float(0.32 + 0.68 * min(clamped * 1.25, 1.0))
            }

            let h = max(barWidth, clamped * bounds.height)
            let x = startX + CGFloat(i) * (barWidth + barSpacing) + barWidth * 0.5

            let bar = barLayers[i]
            bar.position = CGPoint(x: x, y: midY)
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: h)
            bar.opacity = opacity
        }
        CATransaction.commit()
    }
}

/// SwiftUI bridge hosting the Core Animation `CALayer` waveform view.
public struct CALayerWaveformView: NSViewRepresentable {
    public let bands: [Float]
    public var rms: Float = 0
    public var barCount: Int = 24
    public var barWidth: CGFloat = 2.2
    public var barSpacing: CGFloat = 2.0
    public var color: NSColor = .labelColor
    public var style: WaveformVisualStyle = .scrollingTrace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        bands: [Float],
        rms: Float = 0,
        barCount: Int = 24,
        barWidth: CGFloat = 2.2,
        barSpacing: CGFloat = 2.0,
        color: NSColor = .labelColor,
        style: WaveformVisualStyle = .scrollingTrace
    ) {
        self.bands = bands
        self.rms = rms
        self.barCount = barCount
        self.barWidth = barWidth
        self.barSpacing = barSpacing
        self.color = color
        self.style = style
    }

    public func makeNSView(context: Context) -> CoreAnimationWaveformHostView {
        CoreAnimationWaveformHostView(
            barCount: barCount,
            barWidth: barWidth,
            barSpacing: barSpacing,
            color: color,
            style: style
        )
    }

    public func updateNSView(_ nsView: CoreAnimationWaveformHostView, context: Context) {
        nsView.updateStyle(color: color, style: style, reduceMotion: reduceMotion)
        nsView.updateLevels(bands, rms: rms)
    }
}

/// Calm horizontal translucent shimmer for the Processing state (Spec Section 8: "Calm shimmer, never a spinner").
public struct LiquidGlassShimmerBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -0.6

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            if reduceMotion {
                Capsule(style: .continuous)
                    .fill(Color.accentColor.opacity(0.45))
            } else {
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.10))

                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.clear, Color.accentColor.opacity(0.65), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(28, geo.size.width * 0.42))
                        .offset(x: phase * geo.size.width)
                }
                .clipShape(Capsule(style: .continuous))
                .onAppear {
                    phase = -0.45
                    withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: false)) {
                        phase = 1.05
                    }
                }
            }
        }
    }
}
