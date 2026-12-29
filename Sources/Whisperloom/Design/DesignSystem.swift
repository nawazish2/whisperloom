import AppKit
import AVFAudio
import Observation
import SwiftUI
import WhisperloomCore

/// Single source of truth for Whisperloom's macOS 26 Liquid Glass & architectural design tokens.
/// Enforces identical page geometry (zero tab-switch shift), strict 6-stop SF Pro / Rounded / Mono scale,
/// and three tactile surface themes (System, Obsidian Dark, Archival Paper).
public enum WhisperloomTheme {
    public static let springFast = Animation.spring(duration: 0.24, bounce: 0.06)
    public static let springSmooth = Animation.smooth(duration: 0.26)

    // Identical spatial grid across all 8 workspace screens (8-pt rhythm, zero layout shift)
    public static let pageHorizontalPadding: CGFloat = 36
    public static let pageTopPadding: CGFloat = 24
    public static let pageBottomPadding: CGFloat = 36
    public static let pageMaxWidth: CGFloat = 840

    public static let accent = Color.accentColor
    public static let accentSoft = Color.accentColor.opacity(0.13)
    public static let emerald = Color(red: 0.16, green: 0.72, blue: 0.42)

    // MARK: - Theme-Aware Surfaces

    public static func canvas(_ scheme: ColorScheme, theme: AppearanceTheme = .system) -> Color {
        if theme == .archivalPaper {
            return Color(red: 0.961, green: 0.947, blue: 0.914) // Warm archival vellum #F5F2E9
        }
        return scheme == .dark
            ? Color(red: 0.067, green: 0.071, blue: 0.080) // Deep obsidian #111214
            : Color(red: 0.965, green: 0.965, blue: 0.958) // Alabaster stone #F6F6F4
    }

    public static func sidebar(_ scheme: ColorScheme) -> Color {
        Color(nsColor: .controlBackgroundColor)
    }

    public static func sheetFill(_ scheme: ColorScheme, theme: AppearanceTheme = .system) -> Color {
        if theme == .archivalPaper {
            return Color(red: 0.992, green: 0.986, blue: 0.969) // Crisp ivory sheet #FDFCF7
        }
        return scheme == .dark
            ? Color(red: 0.098, green: 0.104, blue: 0.118) // Machined graphite #191B1E
            : Color.white
    }

    public static func cardTop(_ scheme: ColorScheme) -> Color {
        sheetFill(scheme)
    }

    public static func cardBottom(_ scheme: ColorScheme) -> Color {
        sheetFill(scheme)
    }

    public static func recessed(_ scheme: ColorScheme, theme: AppearanceTheme = .system) -> Color {
        if theme == .archivalPaper {
            return Color.black.opacity(0.042)
        }
        return scheme == .dark ? Color.white.opacity(0.052) : Color.black.opacity(0.036)
    }

    public static func hairline(_ scheme: ColorScheme, increasedContrast: Bool = false) -> Color {
        if increasedContrast {
            return Color.primary.opacity(0.28)
        }
        return scheme == .dark ? Color.white.opacity(0.082) : Color.black.opacity(0.078)
    }

    public static func topSpecular(_ scheme: ColorScheme) -> Color {
        hairline(scheme)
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

    // MARK: - Strict SF Typography Scale

    public static func displayTitle(_ size: CGFloat = 26) -> Font {
        .system(size: size, weight: .semibold)
    }

    public static func editorialNumber(_ size: CGFloat = 28) -> Font {
        .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
    }

    public static func telemetry(_ size: CGFloat = 11.5) -> Font {
        .system(size: size, weight: .medium, design: .monospaced).monospacedDigit()
    }
}

/// Canonical scroll + width + margin container shared by every workspace screen so switching tabs never shifts layout.
public struct WorkspacePageContainer<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = 24, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content
            }
            .padding(.horizontal, WhisperloomTheme.pageHorizontalPadding)
            .padding(.top, WhisperloomTheme.pageTopPadding)
            .padding(.bottom, WhisperloomTheme.pageBottomPadding)
            .frame(maxWidth: WhisperloomTheme.pageMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

/// Unified editorial page header used at the top of every workspace view.
public struct WorkspacePageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    private let trailing: Trailing

    public init(
        _ title: String,
        subtitle: String,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing
        }
    }
}

extension WorkspacePageHeader where Trailing == EmptyView {
    public init(_ title: String, subtitle: String) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

/// Clean native macOS window canvas.
public struct AmbientCanvasBackground: View {
    @Environment(\.colorScheme) private var scheme
    var theme: AppearanceTheme = .system

    public init(theme: AppearanceTheme = .system) {
        self.theme = theme
    }

    public var body: some View {
        WhisperloomTheme.canvas(scheme, theme: theme)
            .ignoresSafeArea()
    }
}

/// Elevated architectural sheet with crisp 0.75-pt hairline and subtle physical contact shadow.
public struct WhisperloomSurface<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let theme: AppearanceTheme
    private let content: Content

    public init(
        padding: CGFloat = 18,
        cornerRadius: CGFloat = 14,
        theme: AppearanceTheme = .system,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = min(cornerRadius, 16)
        self.theme = theme
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape
                    .fill(WhisperloomTheme.sheetFill(scheme, theme: theme))
                    .shadow(
                        color: .black.opacity(scheme == .dark ? 0.18 : 0.035),
                        radius: scheme == .dark ? 6 : 3,
                        y: 1
                    )
                    .overlay {
                        shape.strokeBorder(
                            WhisperloomTheme.hairline(scheme, increasedContrast: contrast == .increased),
                            lineWidth: contrast == .increased ? 1.1 : 0.75
                        )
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
            withAnimation(.smooth(duration: 0.15)) { isHovered = hovering }
        }
    }
}

/// Tactile physical keycap badge with subtle bottom key-ledge.
public struct KeycapBadge: View {
    @Environment(\.colorScheme) private var scheme
    let label: String

    public init(_ label: String) {
        self.label = label
    }

    public var body: some View {
        Text(label)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.primary.opacity(0.88))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.06), radius: 0, y: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.13), lineWidth: 0.75)
            }
    }
}

/// Apple-Settings-style rounded-square symbol badge for grouped settings rows.
public struct SettingSymbolBadge: View {
    let icon: String
    var tint: Color = .accentColor

    public init(_ icon: String, tint: Color = .accentColor) {
        self.icon = icon
        self.tint = tint
    }

    public var body: some View {
        Image(systemName: icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 26, height: 26)
            .background(tint.opacity(0.13), in: .rect(cornerRadius: 6.5, style: .continuous))
    }
}

/// Cached real macOS application icon badge resolved from bundle identifier.
public struct AppIconBadge: View {
    let bundleID: String
    var fallbackSymbol: String = "waveform"
    var size: CGFloat = 22

    @State private var icon: NSImage?

    @MainActor
    private static let cache = NSCache<NSString, NSImage>()

    public init(bundleID: String, fallbackSymbol: String = "waveform", size: CGFloat = 22) {
        self.bundleID = bundleID
        self.fallbackSymbol = fallbackSymbol
        self.size = size
    }

    public var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: size * 0.24, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: bundleID) {
            guard !bundleID.isEmpty else { return }
            let key = bundleID as NSString
            if let cached = Self.cache.object(forKey: key) {
                icon = cached
                return
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let loaded = NSWorkspace.shared.icon(forFile: url.path)
                Self.cache.setObject(loaded, forKey: key)
                icon = loaded
            }
        }
    }
}

/// Shared audio player for listening back to archived `AudioVault` AAC dictation clips in Home & History.
@Observable
@MainActor
public final class VaultAudioPlayer: NSObject, AVAudioPlayerDelegate {
    public static let shared = VaultAudioPlayer()

    public private(set) var playingFilename: String?
    private var player: AVAudioPlayer?

    private override init() {
        super.init()
    }

    public func toggle(filename: String) {
        if playingFilename == filename {
            stop()
            return
        }
        stop()
        Task { @MainActor in
            guard let url = await AudioVault.shared.fileURL(for: filename),
                  let audioPlayer = try? AVAudioPlayer(contentsOf: url) else {
                return
            }
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()
            if audioPlayer.play() {
                self.player = audioPlayer
                self.playingFilename = filename
            }
        }
    }

    public func stop() {
        player?.stop()
        player = nil
        playingFilename = nil
    }

    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedID = ObjectIdentifier(player)
        Task { @MainActor in
            if let active = VaultAudioPlayer.shared.player, ObjectIdentifier(active) == finishedID {
                VaultAudioPlayer.shared.player = nil
                VaultAudioPlayer.shared.playingFilename = nil
            }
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
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 48, height: 48)
            .background(Color.primary.opacity(0.055), in: .circle)
            .overlay {
                Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            }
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
