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
    let coordinator: WhisperloomSessionCoordinator
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    statusDot
                    Text(leftWingLabel)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.86))
                }
                .frame(width: 72, alignment: .leading)
                .padding(.leading, 18)

                Spacer(minLength: notchWidth)

                HStack(spacing: 6) {
                    if case .listening(_, let isCommand) = coordinator.phase {
                        BarkSpectrumCanvas(
                            bands: Array(coordinator.spectrumBands.suffix(10)),
                            accent: isCommand ? .orange : .white,
                            barWidth: 2.0,
                            spacing: 1.8
                        )
                        .frame(width: 42, height: 14)
                    }

                    if coordinator.phase.isRecordingOrBusy {
                        Button {
                            coordinator.cancelActiveDictation()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.55))
                                .frame(width: 16, height: 16)
                                .background(.white.opacity(0.10), in: .circle)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 72, alignment: .trailing)
                .padding(.trailing, 18)
            }
            .frame(height: notchHeight)

            HStack(spacing: 10) {
                Text(headlineText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.head)

                Spacer(minLength: 6)

                if let trailing = trailingBadge {
                    Text(trailing)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.52))
                }
            }
            .padding(.horizontal, 22)
            .frame(height: 36)
        }
        .frame(width: notchWidth + 152, height: notchHeight + 36)
        .background {
            NotchWingShape(shoulderRadius: 11, bottomRadius: 20)
                .fill(Color.black)
                .overlay {
                    NotchWingShape(shoulderRadius: 11, bottomRadius: 20)
                        .stroke(
                            LinearGradient(
                                colors: [.clear, .white.opacity(0.12)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.6
                        )
                }
                .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(WhisperloomTheme.springFast, value: coordinator.phase)
    }

    @ViewBuilder
    private var statusDot: some View {
        switch coordinator.phase {
        case .listening(_, let isCommand):
            Circle()
                .fill(isCommand ? Color.orange : Color(red: 1.0, green: 0.27, blue: 0.23))
                .frame(width: 7, height: 7)
        case .warmingEngine, .transcribing, .polishing:
            ProgressView()
                .controlSize(.mini)
                .tint(.white)
        case .committed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.green)
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        case .idle:
            Circle().fill(.white.opacity(0.3)).frame(width: 6, height: 6)
        }
    }

    private var leftWingLabel: String {
        switch coordinator.phase {
        case .listening(_, let isCommand):
            if isCommand { return "CMD" }
            return formatElapsed(coordinator.recordingElapsedSeconds)
        case .warmingEngine:
            return "..."
        case .transcribing, .polishing:
            return "ANE"
        case .committed(_, let wpm):
            return wpm > 0 ? "\(wpm)" : "OK"
        case .error:
            return "ERR"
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
            return "Polishing..."
        case .committed(_, let wpm):
            return wpm > 0 ? "Inserted · \(wpm) WPM" : "Inserted"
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
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + sr, y: rect.minY + sr),
            control: CGPoint(x: rect.minX + sr, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.minX + sr, y: rect.maxY - br))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + sr + br, y: rect.maxY),
            control: CGPoint(x: rect.minX + sr, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - sr - br, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - sr, y: rect.maxY - br),
            control: CGPoint(x: rect.maxX - sr, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - sr, y: rect.minY + sr))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - sr, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - 2. True macOS 26 Liquid Glass Capsule HUD (Caret & Floating Dock)

private struct LiquidGlassCapsuleHUDView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    var body: some View {
        HStack(spacing: 11) {
            leadingStatus

            VStack(alignment: .leading, spacing: 1) {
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
            .frame(maxWidth: .infinity, alignment: .leading)

            if case .listening(_, let isCommand) = coordinator.phase {
                BarkSpectrumCanvas(
                    bands: coordinator.spectrumBands,
                    accent: isCommand ? .orange : (scheme == .dark ? .white : .black),
                    barWidth: 2.0,
                    spacing: 1.7
                )
                .frame(width: 82, height: 18)

                Text(formatElapsed(coordinator.recordingElapsedSeconds))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if case .listening(let locked, _) = coordinator.phase, locked {
                Button {
                    coordinator.toggleDictationFromUI()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
                .help("Finish")
            }

            if coordinator.phase.isRecordingOrBusy {
                Button {
                    coordinator.cancelActiveDictation()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(WhisperloomTheme.recessed(scheme), in: .circle)
                }
                .buttonStyle(.plain)
                .help("Cancel (Esc)")
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 376, height: 46)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.12), radius: 14, y: 6)
        .padding(8)
        .animation(WhisperloomTheme.springFast, value: coordinator.phase)
    }

    @ViewBuilder
    private var leadingStatus: some View {
        switch coordinator.phase {
        case .listening(_, let isCommand):
            ZStack {
                Circle()
                    .fill((isCommand ? Color.orange : Color.red).opacity(0.22))
                    .frame(width: 18, height: 18)
                    .scaleEffect(1.0 + CGFloat(coordinator.rmsEnergy) * 0.45)
                Circle()
                    .fill(isCommand ? Color.orange : Color(red: 1.0, green: 0.27, blue: 0.23))
                    .frame(width: 7.5, height: 7.5)
            }
            .frame(width: 18, height: 18)
        case .warmingEngine, .transcribing, .polishing:
            ProgressView()
                .controlSize(.small)
                .frame(width: 18, height: 18)
        case .committed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.green)
                .frame(width: 18, height: 18)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)
                .frame(width: 18, height: 18)
        case .idle:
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
            return "Polishing..."
        case .committed(_, let wpm):
            return wpm > 0 ? "\(wpm) WPM · Pasted" : "Pasted"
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
        default:
            return nil
        }
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
