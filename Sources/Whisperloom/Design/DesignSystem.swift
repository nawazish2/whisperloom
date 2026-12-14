import SwiftUI

/// Single source of truth for macOS 26 Liquid Glass design tokens across every Whisperloom screen (Spec Section 8A).
/// Uses native SF Pro typography, system accent color, flat crisp cards, and 8-pt spacing rhythm.
public enum WhisperloomTheme {
    public static let springFast = Animation.spring(duration: 0.24, bounce: 0.08)
    public static let springSmooth = Animation.smooth(duration: 0.30)

    /// Restrained system-driven accent palette (no decorative gradients or neon).
    public static let accent = Color.accentColor
    public static let accentSoft = Color.accentColor.opacity(0.14)
    public static let emerald = Color.green

    public static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(nsColor: .windowBackgroundColor)
            : Color(nsColor: .windowBackgroundColor)
    }

    public static func sidebar(_ scheme: ColorScheme) -> Color {
        Color(nsColor: .controlBackgroundColor)
    }

    public static func cardTop(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.045) : Color.white
    }

    public static func cardBottom(_ scheme: ColorScheme) -> Color {
        cardTop(scheme)
    }

    public static func recessed(_ scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.06 : 0.045)
    }

    public static func hairline(_ scheme: ColorScheme) -> Color {
        Color.primary.opacity(0.085)
    }

    public static func topSpecular(_ scheme: ColorScheme) -> Color {
        Color.primary.opacity(0.085)
    }

    public static func primaryInk(_ scheme: ColorScheme) -> Color {
        Color.primary
    }

    public static func secondaryInk(_ scheme: ColorScheme) -> Color {
        Color.secondary
    }

    public static func tertiaryInk(_ scheme: ColorScheme) -> Color {
        Color.primary.opacity(0.42)
    }

    // MARK: - SF Pro Type Scale (Spec Section 8A)

    public static func displayTitle(_ size: CGFloat = 24) -> Font {
        .system(size: min(size, 26), weight: .semibold)
    }

    public static func editorialNumber(_ size: CGFloat = 24) -> Font {
        .system(size: size, weight: .semibold).monospacedDigit()
    }
}

/// Clean native macOS window canvas (no decorative radial gradients).
public struct AmbientCanvasBackground: View {
    public init() {}

    public var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .ignoresSafeArea()
    }
}

/// Flat, crisp native macOS 26 card container with 12-pt continuous corners and 1-pt hairline border.
public struct WhisperloomSurface<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let content: Content

    public init(
        padding: CGFloat = 16,
        cornerRadius: CGFloat = 12,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = min(cornerRadius, 14)
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(WhisperloomTheme.cardTop(scheme))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 1)
                    }
            }
    }
}

/// High-contrast native macOS primary capsule action button.
public struct WhisperloomPrimaryButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let icon: String?
    var isDestructiveActive: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    public init(
        _ title: String,
        icon: String? = nil,
        isDestructiveActive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.isDestructiveActive = isDestructiveActive
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background {
                Capsule(style: .continuous)
                    .fill(isDestructiveActive ? Color.red : Color.accentColor)
                    .brightness(isHovered ? 0.05 : 0)
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.01 : 1.0)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.smooth(duration: 0.16)) { isHovered = hovering }
        }
    }
}

/// Crisp native keyboard shortcut cap badge.
public struct KeycapBadge: View {
    let label: String

    public init(_ label: String) {
        self.label = label
    }

    public var body: some View {
        Text(label)
            .font(.callout.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
            }
    }
}

/// Restrained empty-state icon emblem.
public struct AcousticRingsEmblem: View {
    var icon: String = "waveform"

    public init(icon: String = "waveform") {
        self.icon = icon
    }

    public var body: some View {
        Image(systemName: icon)
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(.secondary)
            .frame(width: 48, height: 48)
            .background(Color.primary.opacity(0.05), in: .circle)
    }
}

/// Fallback static spectrum canvas (live HUD uses hardware `CALayerWaveformView`).
public struct BarkSpectrumCanvas: View {
    let bands: [Float]
    var accent: Color = .accentColor
    var barWidth: CGFloat = 2.2
    var spacing: CGFloat = 2.2

    public init(
        bands: [Float],
        accent: Color = .accentColor,
        barWidth: CGFloat = 2.2,
        spacing: CGFloat = 2.2
    ) {
        self.bands = bands
        self.accent = accent
        self.barWidth = barWidth
        self.spacing = spacing
    }

    public var body: some View {
        Canvas { context, size in
            let count = bands.count
            guard count > 0 else { return }
            let totalWidth = CGFloat(count) * barWidth + CGFloat(count - 1) * spacing
            let startX = max(0, (size.width - totalWidth) * 0.5)
            let midY = size.height * 0.5
            let centerIdx = Double(count - 1) * 0.5

            for i in 0..<count {
                let dist = abs(Double(i) - centerIdx) / max(centerIdx, 1)
                let taper = CGFloat(1.0 - 0.30 * dist * dist)
                let level = CGFloat(min(max(bands[i], 0.04), 1.0)) * taper
                let height = max(2.2, level * size.height)
                let x = startX + CGFloat(i) * (barWidth + spacing)
                let rect = CGRect(x: x, y: midY - height * 0.5, width: barWidth, height: height)
                let path = Path(roundedRect: rect, cornerRadius: barWidth * 0.5)
                let opacity = Double(0.35 + 0.65 * min(level * 1.25, 1.0))
                context.fill(path, with: .color(accent.opacity(opacity)))
            }
        }
    }
}
