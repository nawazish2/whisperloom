import AppKit
import SwiftUI
import WhisperloomCore

struct HardwareHUDContainerView: View {
    let coordinator: WhisperloomSessionCoordinator
    let isNotchMode: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    var body: some View {
        if isNotchMode {
            NotchFusionHUDView(
                coordinator: coordinator,
                notchWidth: notchWidth,
                notchHeight: notchHeight
            )
        } else {
            LiquidGlassCapsuleHUDView(coordinator: coordinator)
        }
    }
}

// MARK: - 1. MacBook Hardware Notch Fusion Surface

private struct NotchFusionHUDView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let coordinator: WhisperloomSessionCoordinator
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    statusGlyph
                    Text(leftWingLabel)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.86))
                }
                .frame(width: 72, alignment: .leading)
                .padding(.leading, 18)

                Spacer(minLength: notchWidth)

                HStack(spacing: 6) {
                    if case .listening(_, let isCommand) = coordinator.phase {
                        CALayerWaveformView(
                            bands: coordinator.spectrumBands,
                            rms: coordinator.rmsEnergy,
                            barCount: 11,
                            barWidth: 2.0,
                            barSpacing: 1.8,
                            color: isCommand ? .systemOrange : .white,
                            style: .scrollingTrace
                        )
                        .frame(width: 46, height: 14)
                    }

                    if coordinator.phase.isRecordingOrBusy {
                        Button {
                            coordinator.cancelActiveDictation()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(width: 16, height: 16)
                                .background(.white.opacity(0.12), in: .circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel dictation")
                    }
                }
                .frame(width: 72, alignment: .trailing)
                .padding(.trailing, 18)
            }
            .frame(height: notchHeight)

            HStack(spacing: 10) {
                if case .transcribing = coordinator.phase {
                    LiquidGlassShimmerBar()
                        .frame(width: 64, height: 4)
                } else if case .polishing = coordinator.phase {
                    LiquidGlassShimmerBar()
                        .frame(width: 64, height: 4)
                }

                bottomHeadline
                    .lineLimit(1)
                    .truncationMode(.head)

                Spacer(minLength: 6)

                bottomAction
            }
            .padding(.horizontal, 22)
            .frame(height: 36)
        }
        .frame(width: notchWidth + 168, height: notchHeight + 36)
        .background {
            NotchWingShape(shoulderRadius: 11, bottomRadius: 20)
                .fill(Color.black)
                .overlay {
                    NotchWingShape(shoulderRadius: 11, bottomRadius: 20)
                        .stroke(.white.opacity(0.12), lineWidth: 0.6)
                }
                .shadow(color: .black.opacity(0.40), radius: 12, y: 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.1) : WhisperloomTheme.springFast, value: coordinator.phase)
    }

    @ViewBuilder
    private var bottomHeadline: some View {
        if case .listening(_, let isCommand) = coordinator.phase, !coordinator.liveTranscript.isEmpty {
            let live = coordinator.liveTranscript
            let sep = (live.confirmed.isEmpty || live.hypothesis.isEmpty) ? "" : " "
            let confirmed = Text(live.confirmed).foregroundStyle(.white.opacity(0.95))
            let hypothesis = Text(live.hypothesis).foregroundStyle(.white.opacity(0.55))
            Text("\(confirmed)\(sep)\(hypothesis)")
                .font(.system(size: 12.5, weight: .medium))
                .accessibilityLabel(isCommand ? "Command preview" : "Live transcript")
        } else {
            Text(headlineText)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.94))
        }
    }

    @ViewBuilder
    private var bottomAction: some View {
        switch coordinator.phase {
        case .cancelled(let canUndo) where canUndo:
            Button("Undo") {
                coordinator.undoCancelledDictation()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 10)
            .padding(.vertical, 3.5)
            .background(.white, in: .capsule)
        case .unpasted(let text):
            HStack(spacing: 6) {
                Button("Copy") {
                    coordinator.copyUnpastedText(text)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(.white.opacity(0.16), in: .capsule)

                Button("Allow") {
                    coordinator.permissions.promptAccessibility()
                    coordinator.dismissHUDCard()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(.white, in: .capsule)
            }
        case .permissionRevoked(_, let anchor):
            Button("Fix") {
                coordinator.permissions.openSystemPane(anchor)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(.white, in: .capsule)
        default:
            if let trailing = trailingBadge {
                Text(trailing)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.52))
            }
        }
    }

    @ViewBuilder
    private var statusGlyph: some View {
        switch coordinator.phase {
        case .listening(_, let isCommand):
            Circle()
                .fill(isCommand ? Color.orange : Color.red)
                .frame(width: 7, height: 7)
        case .warmingEngine, .transcribing, .polishing:
            Circle()
                .fill(Color.white.opacity(0.75))
                .frame(width: 6, height: 6)
        case .tooQuiet:
            Image(systemName: "mic.slash")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.orange)
        case .cancelled:
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.8))
        case .unpasted:
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.orange)
        case .committed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: coordinator.phase)
        case .permissionRevoked, .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        case .idle:
            Circle().fill(.white.opacity(0.3)).frame(width: 6, height: 6)
        }
    }

    private var leftWingLabel: String {
        switch coordinator.phase {
        case .listening(_, let isCommand):
            return isCommand ? "CMD" : formatElapsed(coordinator.recordingElapsedSeconds)
        case .warmingEngine:
            return "ANE"
        case .transcribing, .polishing:
            return "SYNC"
        case .tooQuiet:
            return "QUIET"
        case .cancelled:
            return "UNDO"
        case .unpasted:
            return "COPY"
        case .committed(_, let wpm, _):
            return wpm > 0 ? "\(wpm)" : "DONE"
        case .permissionRevoked, .error:
            return "FIX"
        case .idle:
            return ""
        }
    }

    private var headlineText: String {
        switch coordinator.phase {
        case .warmingEngine:
            return "Listening..."
        case .listening(_, let isCommand):
            if !coordinator.streamingPreview.isEmpty {
                return coordinator.streamingPreview
            }
            return isCommand ? "Speak instruction for selection..." : "Listening"
        case .transcribing:
            return "Transcribing..."
        case .polishing:
            return "Refining..."
        case .tooQuiet:
            return "No speech heard. Move closer to your mic."
        case .cancelled(let canUndo):
            return canUndo ? "Dictation cancelled" : "Cancelled"
        case .unpasted:
            return "Copied, not pasted. Press ⌘V."
        case .committed(_, let wpm, _):
            return wpm > 0 ? "Inserted · \(wpm) WPM" : "Inserted"
        case .permissionRevoked(let msg, _):
            return msg
        case .error(let msg):
            return msg
        case .idle:
            return ""
        }
    }

    private var trailingBadge: String? {
        switch coordinator.phase {
        case .listening(let locked, _):
            return locked ? "\(coordinator.store.preferences.shortcut.pillGlyph) done" : "Esc"
        default:
            return nil
        }
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct NotchWingShape: Shape {
    var shoulderRadius: CGFloat
    var bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let sr = shoulderRadius
        let br = bottomRadius
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + sr, y: rect.minY + sr), control: CGPoint(x: rect.minX + sr, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + sr, y: rect.maxY - br))
        p.addQuadCurve(to: CGPoint(x: rect.minX + sr + br, y: rect.maxY), control: CGPoint(x: rect.minX + sr, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - sr - br, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - sr, y: rect.maxY - br), control: CGPoint(x: rect.maxX - sr, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - sr, y: rect.minY + sr))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - sr, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 2. Native macOS 26 Liquid Glass Capsule HUD (All States + Cancel Undo + Unpasted + Accessibility)

private struct LiquidGlassCapsuleHUDView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let coordinator: WhisperloomSessionCoordinator

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            pillContent
                .padding(.horizontal, 16)
                .frame(width: 404, height: 50)
                .modifier(LiquidGlassSurfaceModifier(
                    reduceTransparency: reduceTransparency,
                    increasedContrast: contrast == .increased
                ))
                .shadow(color: .black.opacity(scheme == .dark ? 0.24 : 0.10), radius: 12, y: 5)
                .padding(8)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.1) : WhisperloomTheme.springFast, value: coordinator.phase)
    }

    private var pillContent: some View {
        HStack(spacing: 12) {
            leadingStatus

            VStack(alignment: .leading, spacing: 2) {
                if case .committed(let preview, let wpm, let lowConf) = coordinator.phase, !lowConf.isEmpty {
                    HStack(spacing: 6) {
                        Text(wpm > 0 ? "\(wpm) WPM" : "Inserted")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)

                        Text("· Tap to save:")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        ForEach(lowConf.prefix(2)) { item in
                            Button {
                                coordinator.addDictionaryTerm(heard: item.word, intended: item.word, category: .learned)
                            } label: {
                                Text(item.word)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .underline(true, color: .accentColor)
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                            .help("Add \"\(item.word)\" to dictionary")
                        }
                    }
                    .lineLimit(1)
                    .accessibilityLabel("Inserted \(preview)")
                } else if case .listening = coordinator.phase, !coordinator.liveTranscript.isEmpty {
                    let live = coordinator.liveTranscript
                    let sep = (live.confirmed.isEmpty || live.hypothesis.isEmpty) ? "" : " "
                    let confirmed = Text(live.confirmed).foregroundStyle(.primary)
                    let hypothesis = Text(live.hypothesis).foregroundStyle(.secondary)
                    Text("\(confirmed)\(sep)\(hypothesis)")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.head)

                    if let sub = subtitleText {
                        Text(sub)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text(primaryTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.head)

                    if let sub = subtitleText {
                        Text(sub)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingAccessory
        }
    }

    @ViewBuilder
    private var leadingStatus: some View {
        switch coordinator.phase {
        case .listening(_, let isCommand):
            Circle()
                .fill(isCommand ? Color.orange : Color.red)
                .frame(width: 8, height: 8)
                .frame(width: 18, height: 18)
                .accessibilityLabel(isCommand ? "Command mode listening" : "Listening")
        case .warmingEngine, .transcribing, .polishing:
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 18, height: 18)
        case .tooQuiet:
            Image(systemName: "mic.slash")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.orange)
                .frame(width: 18, height: 18)
        case .cancelled:
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
        case .unpasted:
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.orange)
                .frame(width: 18, height: 18)
        case .committed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: coordinator.phase)
                .frame(width: 18, height: 18)
        case .permissionRevoked, .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)
                .frame(width: 18, height: 18)
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder
    private var trailingAccessory: some View {
        switch coordinator.phase {
        case .listening(let locked, let isCommand):
            HStack(spacing: 8) {
                CALayerWaveformView(
                    bands: coordinator.spectrumBands,
                    rms: coordinator.rmsEnergy,
                    barCount: 20,
                    barWidth: 2.0,
                    barSpacing: 1.7,
                    color: isCommand ? .systemOrange : (scheme == .dark ? .white : .labelColor),
                    style: .scrollingTrace
                )
                .frame(width: 74, height: 18)

                Text(formatElapsed(coordinator.recordingElapsedSeconds))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)

                if locked {
                    Button {
                        coordinator.toggleDictationFromUI()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Finish dictation")
                }

                Button {
                    coordinator.cancelActiveDictation()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Color.primary.opacity(0.08), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel dictation")
            }

        case .warmingEngine, .transcribing, .polishing:
            LiquidGlassShimmerBar()
                .frame(width: 72, height: 5)

        case .cancelled(let canUndo):
            if canUndo {
                Button("Undo") {
                    coordinator.undoCancelledDictation()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            } else {
                Button("Dismiss") {
                    coordinator.dismissHUDCard()
                }
                .controlSize(.small)
            }

        case .unpasted(let text):
            HStack(spacing: 6) {
                Button("Copy") {
                    coordinator.copyUnpastedText(text)
                }
                .controlSize(.small)
                Button("Allow") {
                    coordinator.permissions.promptAccessibility()
                    coordinator.dismissHUDCard()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }

        case .permissionRevoked(_, let anchor):
            Button("Fix") {
                coordinator.permissions.openSystemPane(anchor)
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)

        default:
            EmptyView()
        }
    }

    private var primaryTitle: String {
        switch coordinator.phase {
        case .warmingEngine:
            return "Listening..."
        case .listening(_, let isCommand):
            if !coordinator.streamingPreview.isEmpty {
                return coordinator.streamingPreview
            }
            return isCommand ? "Edit selection..." : "Listening"
        case .transcribing:
            return "Transcribing..."
        case .polishing:
            return "Refining..."
        case .tooQuiet:
            return "No speech heard. Speak a bit closer."
        case .cancelled(let canUndo):
            return canUndo ? "Dictation cancelled" : "Cancelled"
        case .unpasted:
            return "Copied, not pasted"
        case .committed(_, let wpm, _):
            return wpm > 0 ? "\(wpm) WPM · Inserted" : "Inserted"
        case .permissionRevoked(let msg, _):
            return msg
        case .error(let msg):
            return msg
        case .idle:
            return "Ready"
        }
    }

    private var subtitleText: String? {
        switch coordinator.phase {
        case .listening(let locked, _):
            let key = coordinator.store.preferences.shortcut.pillGlyph
            return locked ? "Tap \(key) to finish" : "Release \(key) to paste"
        case .cancelled(let canUndo):
            return canUndo ? "Click Undo within 5s to transcribe anyway" : nil
        case .unpasted:
            return "Press ⌘V to paste, or allow Accessibility"
        default:
            return nil
        }
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct LiquidGlassSurfaceModifier: ViewModifier {
    let reduceTransparency: Bool
    let increasedContrast: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: .capsule)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(increasedContrast ? 0.45 : 0.18), lineWidth: increasedContrast ? 1.2 : 0.75)
                }
        } else {
            content
                .glassEffect(.regular, in: .capsule)
                .overlay {
                    if increasedContrast {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.40), lineWidth: 1.0)
                    }
                }
        }
    }
}
