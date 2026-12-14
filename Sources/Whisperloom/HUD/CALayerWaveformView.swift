import AppKit
import QuartzCore
import SwiftUI

/// High-efficiency Core Animation (`CALayer`) waveform renderer (Spec Section 1 & 8).
/// Updates 24 hardware-composited `CALayer` bars directly on the GPU compositor with zero SwiftUI view redraws at 60/120 fps.
public final class CoreAnimationWaveformHostView: NSView {
    private var barLayers: [CALayer] = []
    private let barCount: Int
    private let barWidth: CGFloat
    private let barSpacing: CGFloat
    private var barColor: NSColor
    private var reduceMotion: Bool = false

    public init(barCount: Int = 24, barWidth: CGFloat = 2.2, barSpacing: CGFloat = 2.0, color: NSColor = .labelColor) {
        self.barCount = barCount
        self.barWidth = barWidth
        self.barSpacing = barSpacing
        self.barColor = color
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
            // Disable implicit Core Animation cross-fade/position lag for 120Hz crisp response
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
        positionBars(levels: Array(repeating: 0.08, count: barCount))
    }

    public func updateStyle(color: NSColor, reduceMotion: Bool) {
        self.barColor = color
        self.reduceMotion = reduceMotion
        let cg = color.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers {
            bar.backgroundColor = cg
        }
        CATransaction.commit()
    }

    /// Direct compositor-level update from smoothed audio spectrum bands (zero SwiftUI invalidations).
    public func updateLevels(_ bands: [Float]) {
        positionBars(levels: bands)
    }

    private func positionBars(levels: [Float]) {
        guard bounds.width > 0, bounds.height > 0, !barLayers.isEmpty else { return }
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
        let startX = max(0, (bounds.width - totalWidth) * 0.5)
        let midY = bounds.height * 0.5
        let centerIdx = Double(barCount - 1) * 0.5

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<barCount {
            let rawLevel: Float = i < levels.count ? levels[i] : 0.06
            // Quantize to 4 calm steps when Reduce Motion is enabled
            let effectiveLevel: Float = reduceMotion ? (round(rawLevel * 4.0) / 4.0) : rawLevel
            let dist = abs(Double(i) - centerIdx) / max(centerIdx, 1)
            let taper = CGFloat(1.0 - 0.30 * dist * dist)
            let clamped = CGFloat(min(max(effectiveLevel, 0.06), 1.0)) * taper
            let h = max(2.4, clamped * bounds.height)
            let x = startX + CGFloat(i) * (barWidth + barSpacing) + barWidth * 0.5

            let bar = barLayers[i]
            bar.position = CGPoint(x: x, y: midY)
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: h)
            bar.opacity = Float(0.32 + 0.68 * min(clamped * 1.25, 1.0))
        }
        CATransaction.commit()
    }
}

/// SwiftUI bridge hosting the Core Animation `CALayer` waveform view.
public struct CALayerWaveformView: NSViewRepresentable {
    public let bands: [Float]
    public var barCount: Int = 24
    public var barWidth: CGFloat = 2.2
    public var barSpacing: CGFloat = 2.0
    public var color: NSColor = .labelColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        bands: [Float],
        barCount: Int = 24,
        barWidth: CGFloat = 2.2,
        barSpacing: CGFloat = 2.0,
        color: NSColor = .labelColor
    ) {
        self.bands = bands
        self.barCount = barCount
        self.barWidth = barWidth
        self.barSpacing = barSpacing
        self.color = color
    }

    public func makeNSView(context: Context) -> CoreAnimationWaveformHostView {
        CoreAnimationWaveformHostView(
            barCount: barCount,
            barWidth: barWidth,
            barSpacing: barSpacing,
            color: color
        )
    }

    public func updateNSView(_ nsView: CoreAnimationWaveformHostView, context: Context) {
        nsView.updateStyle(color: color, reduceMotion: reduceMotion)
        nsView.updateLevels(bands)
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
