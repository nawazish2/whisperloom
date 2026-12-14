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
        case .sending:
            Button("Don't send") {
                coordinator.cancelPendingAutoSend()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(.white, in: .capsule)
        case .meetingDetected:
            HStack(spacing: 6) {
                Button("Start notes") {
                    coordinator.acceptDetectedMeeting()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(.white, in: .capsule)

                Button {
                    coordinator.dismissDetectedMeeting()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 18, height: 18)
                        .background(.white.opacity(0.14), in: .circle)
                }
                .buttonStyle(.plain)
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
        case .sending:
            Image(systemName: "return")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.green)
        case .meetingDetected:
            Image(systemName: "video.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.yellow)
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
        case .sending:
            return "SEND"
        case .meetingDetected:
            return "CALL"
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
        case .sending(let app):
            return "Sending to \(app)..."
        case .meetingDetected(let platform, _):
            return "\(platform) detected"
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

// MARK: - 2. Compact Jewel macOS 26 Liquid Glass Pill + Floating Live Transcript Bubble

private struct LiquidGlassCapsuleHUDView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let coordinator: WhisperloomSessionCoordinator

    private var spring: Animation? {
        reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)
    }

    private var swapTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: .bottom))
    }

    var body: some View {
        VStack(alignment: .center, spacing: 7) {
            Spacer(minLength: 0)

            // Separate floating live transcript bubble above the compact pill (confirmed bright + provisional dimmed)
            if coordinator.phase.isRecordingOrBusy, !coordinator.liveTranscript.isEmpty {
                livePreviewBubble
                    .transition(swapTransition)
            }

            // Compact morphing Liquid Glass jewel capsule
            GlassEffectContainer(spacing: 8) {
                capsuleBody
                    .modifier(LiquidGlassPillModifier(
                        cornerRadius: pillCornerRadius,
                        reduceTransparency: reduceTransparency,
                        increasedContrast: contrast == .increased
                    ))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.14), radius: 10, y: 4)
            }
        }
        .padding(.bottom, 10)
        .padding(.horizontal, 12)
        .frame(width: 420, height: 156, alignment: .bottom)
        .animation(spring, value: coordinator.phase)
        .animation(spring, value: coordinator.liveTranscript.isEmpty)
    }

    private var pillCornerRadius: CGFloat {
        switch coordinator.phase {
        case .listening, .warmingEngine, .transcribing, .polishing, .tooQuiet, .committed:
            return 16
        case .cancelled, .unpasted, .sending, .meetingDetected, .permissionRevoked, .error:
            return 18
        case .idle:
            return 14
        }
    }

    private var livePreviewBubble: some View {
        let live = coordinator.liveTranscript
        let sep = (live.confirmed.isEmpty || live.hypothesis.isEmpty) ? "" : " "
        let confirmed = Text(live.confirmed).foregroundStyle(.primary)
        let hypothesis = Text(live.hypothesis).foregroundStyle(.secondary)

        return Text("\(confirmed)\(sep)\(hypothesis)")
            .font(.system(size: 13, weight: .regular))
            .lineLimit(2)
            .truncationMode(.head)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 348, alignment: .leading)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .modifier(LiquidGlassPillModifier(
                cornerRadius: 14,
                reduceTransparency: reduceTransparency,
                increasedContrast: contrast == .increased
            ))
            .allowsHitTesting(false)
            .accessibilityLabel("Live transcript")
    }

    @ViewBuilder
    private var capsuleBody: some View {
        switch coordinator.phase {
        case .warmingEngine:
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: 6, height: 6)
                LiquidGlassShimmerBar()
                    .frame(width: 58, height: 4)
            }
            .padding(.horizontal, 14)
            .frame(height: 30)

        case .listening(let locked, let isCommand):
            HStack(spacing: 7) {
                if locked {
                    Button {
                        coordinator.cancelActiveDictation()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Color.primary.opacity(0.10), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel dictation (Esc)")
                    .accessibilityLabel("Cancel dictation")
                } else {
                    Circle()
                        .fill(isCommand ? Color.orange : Color.red)
                        .frame(width: 6.5, height: 6.5)
                        .accessibilityLabel(isCommand ? "Command mode listening" : "Listening")
                }

                CALayerWaveformView(
                    bands: coordinator.spectrumBands,
                    rms: coordinator.rmsEnergy,
                    barCount: locked ? 11 : 14,
                    barWidth: 2.0,
                    barSpacing: 2.1,
                    color: isCommand ? .systemOrange : (scheme == .dark ? .white : .labelColor),
                    style: .scrollingTrace
                )
                .frame(width: locked ? 46 : 58, height: 16)

                if locked {
                    Button {
                        coordinator.toggleDictationFromUI()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.accentColor, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .help("Finish dictation")
                    .accessibilityLabel("Finish dictation")
                }
            }
            .padding(.horizontal, locked ? 6 : 12)
            .frame(height: 30)

        case .transcribing, .polishing:
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tint)
                LiquidGlassShimmerBar()
                    .frame(width: 66, height: 4.5)
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .accessibilityLabel("Transcribing")

        case .tooQuiet:
            HStack(spacing: 8) {
                Image(systemName: "mic.slash")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.orange)
                Text("No speech heard")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 14)
            .frame(height: 32)

        case .committed(let preview, let wpm, let lowConf):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: coordinator.phase)

                if !lowConf.isEmpty {
                    Text(wpm > 0 ? "\(wpm) WPM" : "Inserted")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                    Text("·")
                        .foregroundStyle(.tertiary)
                    ForEach(lowConf.prefix(2)) { item in
                        Button {
                            coordinator.addDictionaryTerm(heard: item.word, intended: item.word, category: .learned)
                        } label: {
                            Text(item.word)
                                .font(.system(size: 12, weight: .medium))
                                .underline(true, color: .accentColor)
                        }
                        .buttonStyle(.plain)
                        .help("Add \"\(item.word)\" to dictionary")
                    }
                } else {
                    Text(wpm > 0 ? "\(wpm) WPM" : "Inserted")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
            .accessibilityLabel("Inserted \(preview)")

        case .cancelled(let canUndo):
            HStack(spacing: 12) {
                Text("Dictation cancelled")
                    .font(.system(size: 12.5, weight: .medium))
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
            }
            .padding(.horizontal, 14)
            .frame(height: 38)

        case .unpasted(let text):
            HStack(spacing: 10) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Copied, not pasted")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Press ⌘V or allow Accessibility")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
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
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

        case .sending(let appName):
            HStack(spacing: 10) {
                Image(systemName: "return")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sending to \(appName)...")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Hold Shift next time to paste only")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Button("Don't send") {
                    coordinator.cancelPendingAutoSend()
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

        case .meetingDetected(let platform, _):
            HStack(spacing: 10) {
                Image(systemName: "video.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Meeting detected")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(platform)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Button("Start notes") {
                    coordinator.acceptDetectedMeeting()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                Button {
                    coordinator.dismissDetectedMeeting()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(0.08), in: .circle)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

        case .permissionRevoked(let msg, let anchor):
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.orange)
                Text(msg)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Button("Fix") {
                    coordinator.permissions.openSystemPane(anchor)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)

        case .error(let msg):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.orange)
                Text(msg)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

        case .idle:
            EmptyView()
        }
    }
}

private struct LiquidGlassPillModifier: ViewModifier {
    let cornerRadius: CGFloat
    let reduceTransparency: Bool
    let increasedContrast: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(increasedContrast ? 0.5 : 0.18), lineWidth: increasedContrast ? 1.2 : 0.75)
                }
        } else {
            content
                .glassEffect(.regular, in: shape)
                .overlay {
                    if increasedContrast {
                        shape.strokeBorder(Color.primary.opacity(0.45), lineWidth: 1.0)
                    }
                }
        }
    }
}
