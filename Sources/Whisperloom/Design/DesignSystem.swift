import SwiftUI

public enum WhisperloomTheme {
    public static let springFast = Animation.spring(response: 0.26, dampingFraction: 0.85)
    public static let springSmooth = Animation.spring(response: 0.38, dampingFraction: 0.88)

    /// Warm studio vermilion (Leica / Teenage Engineering hardware accent — replaces stock macOS blue).
    public static let accent = Color(red: 0.94, green: 0.36, blue: 0.25)
    public static let accentSoft = Color(red: 0.94, green: 0.36, blue: 0.25).opacity(0.14)
    public static let emerald = Color(red: 0.22, green: 0.78, blue: 0.48)

    public static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.052, green: 0.052, blue: 0.060) // Rich warm obsidian
            : Color(red: 0.969, green: 0.961, blue: 0.945) // Warm archival paper
    }

    public static func sidebar(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.068, green: 0.068, blue: 0.078)
            : Color(red: 0.937, green: 0.925, blue: 0.902)
    }

    public static func cardTop(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.098, green: 0.098, blue: 0.112)
            : Color.white
    }

    public static func cardBottom(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.078, green: 0.078, blue: 0.090)
            : Color(red: 0.992, green: 0.990, blue: 0.984)
    }

    public static func recessed(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.036)
            : Color.black.opacity(0.035)
    }

    public static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.075)
    }

    public static func topSpecular(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.14)
            : Color.white.opacity(0.90)
    }

    public static func primaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.955, green: 0.950, blue: 0.935) // Warm ivory
            : Color(red: 0.095, green: 0.095, blue: 0.105) // Deep espresso ink
    }

    public static func secondaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.60, green: 0.60, blue: 0.64)
            : Color(red: 0.42, green: 0.41, blue: 0.39)
    }

    public static func tertiaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.40, green: 0.40, blue: 0.44)
            : Color(red: 0.58, green: 0.57, blue: 0.54)
    }

    // MARK: - Editorial Typography

    public static func displayTitle(_ size: CGFloat = 30) -> Font {
        .system(size: size, weight: .medium, design: .serif)
    }

    public static func editorialNumber(_ size: CGFloat = 26) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }
}

/// Subtle warm studio ambient atmosphere behind the main canvas.
public struct AmbientCanvasBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        ZStack {
            WhisperloomTheme.canvas(scheme)

            RadialGradient(
                colors: [
                    WhisperloomTheme.accent.opacity(scheme == .dark ? 0.055 : 0.045),
                    Color.clear
                ],
                center: UnitPoint(x: 0.55, y: 0.0),
                startRadius: 20,
                endRadius: 520
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

/// Elevated tactile surface with top-lit specular hairline and gentle ambient shadow.
public struct WhisperloomSurface<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let content: Content

    public init(
        padding: CGFloat = 18,
        cornerRadius: CGFloat = 16,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [WhisperloomTheme.cardTop(scheme), WhisperloomTheme.cardBottom(scheme)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [WhisperloomTheme.topSpecular(scheme), WhisperloomTheme.hairline(scheme)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.65
                            )
                    }
                    .shadow(
                        color: .black.opacity(scheme == .dark ? 0.32 : 0.05),
                        radius: scheme == .dark ? 18 : 12,
                        y: scheme == .dark ? 8 : 4
                    )
            }
    }
}

/// Tactile primary pill button — warm ivory in dark mode, deep ink in light mode (zero stock macOS blue).
public struct WhisperloomPrimaryButton: View {
    @Environment(\.colorScheme) private var scheme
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
            HStack(spacing: 7) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isDestructiveActive ? Color.white : WhisperloomTheme.accent)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(foreground)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8.5)
            .background {
                Capsule(style: .continuous)
                    .fill(background)
                    .shadow(
                        color: (isDestructiveActive ? WhisperloomTheme.accent : Color.black).opacity(isHovered ? 0.28 : 0.16),
                        radius: isHovered ? 12 : 6,
                        y: isHovered ? 4 : 2
                    )
            }
            .scaleEffect(isHovered ? 1.015 : 1.0)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(WhisperloomTheme.springFast) { isHovered = hovering }
        }
    }

    private var background: Color {
        if isDestructiveActive { return WhisperloomTheme.accent }
        return scheme == .dark ? Color(red: 0.955, green: 0.948, blue: 0.930) : Color(red: 0.10, green: 0.10, blue: 0.115)
    }

    private var foreground: Color {
        if isDestructiveActive { return .white }
        return scheme == .dark ? Color(red: 0.07, green: 0.07, blue: 0.08) : Color(red: 0.97, green: 0.96, blue: 0.94)
    }
}

/// Sculpted keycap badge with subtle tactile bottom ledge.
public struct KeycapBadge: View {
    @Environment(\.colorScheme) private var scheme
    let label: String

    public init(_ label: String) {
        self.label = label
    }

    public var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(WhisperloomTheme.recessed(scheme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.6)
                    }
                    .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.06), radius: 0, y: 1)
            }
    }
}

/// Subtle concentric acoustic rings emblem used in empty studio states.
public struct AcousticRingsEmblem: View {
    @Environment(\.colorScheme) private var scheme
    var icon: String = "waveform"

    public init(icon: String = "waveform") {
        self.icon = icon
    }

    public var body: some View {
        ZStack {
            ForEach([84.0, 62.0, 42.0], id: \.self) { diameter in
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                WhisperloomTheme.accent.opacity(diameter == 42 ? 0.35 : 0.14),
                                WhisperloomTheme.hairline(scheme).opacity(0.4)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                    .frame(width: diameter, height: diameter)
            }

            Circle()
                .fill(WhisperloomTheme.accentSoft)
                .frame(width: 40, height: 40)

            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(WhisperloomTheme.accent)
        }
    }
}

/// GPU-accelerated 24-band Bark vocal formant visualizer rendered via SwiftUI `Canvas`.
public struct BarkSpectrumCanvas: View {
    let bands: [Float]
    var accent: Color = WhisperloomTheme.accent
    var barWidth: CGFloat = 2.2
    var spacing: CGFloat = 2.2

    public init(
        bands: [Float],
        accent: Color = WhisperloomTheme.accent,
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
                let opacity = Double(0.32 + 0.68 * min(level * 1.25, 1.0))
                context.fill(path, with: .color(accent.opacity(opacity)))
            }
        }
    }
}
