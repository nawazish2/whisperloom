import AppKit
import SwiftUI
import WhisperloomCore

struct HomeDashboardView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection
    @FocusState private var sandboxFieldFocused: Bool

    private var isPaper: Bool {
        coordinator.store.preferences.appearanceTheme == .archivalPaper
    }

    private var cardFill: Color {
        if isPaper { return Color(red: 1, green: 253 / 255, blue: 248 / 255) }
        return scheme == .dark ? Color.white.opacity(0.045) : Color.white
    }

    private var cardStroke: Color {
        Color.primary.opacity(0.08)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                dictationHeroCard

                usageSection

                recentSection

                setupSection

                scratchpadSection
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onChange(of: sandboxFieldFocused) { _, focused in
            coordinator.isSandboxFocused = focused
        }
    }

    // MARK: - 1. Hero Dictation Panel

    private var dictationHeroCard: some View {
        let isRecording: Bool = {
            if case .listening = coordinator.phase { return true }
            return false
        }()
        let isWorking = coordinator.phase.isRecordingOrBusy && !isRecording
        let modelMissing = coordinator.store.preferences.selectedEngine.requiresDownload
            && !coordinator.isEngineInstalled(coordinator.store.preferences.selectedEngine)

        return HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(heroHeadline(isRecording: isRecording, isWorking: isWorking))
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(-0.4)
                    .contentTransition(.opacity)

                if isRecording {
                    HStack(spacing: 12) {
                        CALayerWaveformView(
                            bands: coordinator.spectrumBands,
                            rms: coordinator.rmsEnergy,
                            barCount: 24,
                            barWidth: 2.2,
                            barSpacing: 2.2,
                            color: .systemRed,
                            style: .scrollingTrace
                        )
                        .frame(width: 112, height: 18)

                        Text(formatElapsed(coordinator.recordingElapsedSeconds))
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                } else if isWorking {
                    HStack(spacing: 12) {
                        LiquidGlassShimmerBar()
                            .frame(width: 84, height: 5)
                        Text("Your words will appear where you were typing.")
                            .foregroundStyle(.secondary)
                    }
                } else if !coordinator.permissions.microphoneGranted {
                    Text("Whisperloom needs your microphone to hear you locally.")
                        .foregroundStyle(.secondary)
                } else if modelMissing {
                    Text("Download \(coordinator.store.preferences.selectedEngine.title) once, then dictate offline on the Neural Engine.")
                        .foregroundStyle(.secondary)
                } else if let err = coordinator.shortcutStatusError {
                    Text(err)
                        .font(.callout)
                        .foregroundStyle(.orange)
                } else {
                    HStack(spacing: 5) {
                        Text("Hold")
                        KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                        Text("in any app and start talking.")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                if coordinator.phase.isRecordingOrBusy {
                    Button("Cancel") {
                        coordinator.cancelActiveDictation()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }

                if isRecording {
                    Button {
                        coordinator.toggleDictationFromUI()
                    } label: {
                        Label("Finish", systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
                } else if isWorking {
                    Text("Processing")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                } else if !coordinator.permissions.microphoneGranted {
                    Button {
                        Task { _ = await coordinator.permissions.requestMicrophone() }
                    } label: {
                        Label("Allow Microphone", systemImage: "mic.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else if modelMissing {
                    Button {
                        selectedSection = .settings
                    } label: {
                        Label("Get Model", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Button {
                        coordinator.toggleDictationFromUI()
                    } label: {
                        Label("Start dictating", systemImage: "mic.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .fixedSize()
        }
        .padding(24)
        .frame(minHeight: 112)
        .background(cardFill, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isRecording ? Color.red.opacity(0.45) : cardStroke, lineWidth: 1)
        }
        .animation(.smooth(duration: 0.25), value: coordinator.phase)
    }

    private func heroHeadline(isRecording: Bool, isWorking: Bool) -> String {
        if isRecording { return "Listening..." }
        if isWorking { return "Transcribing..." }
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    // MARK: - 2. Usage Stats Strip

    private var usageSection: some View {
        let store = coordinator.store
        let tiles = [
            HomeStatTile(
                label: "Words dictated",
                value: store.totalWordsDictated.formatted(),
                unit: nil,
                cardFill: cardFill,
                cardStroke: cardStroke
            ),
            HomeStatTile(
                label: "Average pace",
                value: store.averageWPM > 0 ? "\(store.averageWPM)" : "—",
                unit: store.averageWPM > 0 ? "wpm" : nil,
                cardFill: cardFill,
                cardStroke: cardStroke
            ),
            HomeStatTile(
                label: "Time saved",
                value: store.formattedTimeSaved,
                unit: nil,
                cardFill: cardFill,
                cardStroke: cardStroke
            ),
            HomeStatTile(
                label: "Current streak",
                value: "\(store.currentStreakDays)",
                unit: store.currentStreakDays == 1 ? "day" : "days",
                cardFill: cardFill,
                cardStroke: cardStroke
            )
        ]

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Usage")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    selectedSection = .insights
                } label: {
                    HStack(spacing: 3) {
                        Text("Insights")
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    ForEach(tiles, id: \.label) { $0.frame(minWidth: 136, idealWidth: 160) }
                }
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow { tiles[0]; tiles[1] }
                    GridRow { tiles[2]; tiles[3] }
                }
            }
        }
    }

    // MARK: - 3. Recent Dictations with Real App Icons

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !coordinator.store.history.isEmpty {
                    Button {
                        selectedSection = .history
                    } label: {
                        HStack(spacing: 3) {
                            Text("View all \(coordinator.store.history.count.formatted())")
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            if coordinator.store.history.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("Nothing here yet")
                        .font(.headline)
                    HStack(spacing: 4) {
                        Text("Hold")
                        KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                        Text("in any app and your words will show up here.")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(cardFill, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(cardStroke, lineWidth: 1)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(coordinator.store.history.prefix(5).enumerated()), id: \.element.id) { idx, record in
                        if idx > 0 {
                            Divider().padding(.horizontal, 12)
                        }
                        RecentAppRow(record: record) {
                            selectedSection = .history
                        }
                    }
                }
                .padding(4)
                .background(cardFill, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(cardStroke, lineWidth: 1)
                }
            }
        }
    }

    // MARK: - 4. Clickable Setup Status Tiles

    private var setupSection: some View {
        let engine = coordinator.store.preferences.selectedEngine
        let modelReady = coordinator.isEngineInstalled(engine)
        let micReady = coordinator.permissions.microphoneGranted
        let axReady = coordinator.permissions.accessibilityGranted

        let tiles = [
            HomeSetupTile(
                symbol: "cpu",
                title: "Speech model",
                value: engine.title,
                detail: modelReady ? (engine == .parakeetV3ANE ? "Runs locally · Try Ultra" : "Runs on this Mac") : "Not downloaded yet",
                ready: modelReady,
                cardFill: cardFill,
                cardStroke: cardStroke
            ) {
                selectedSection = .settings
            },
            HomeSetupTile(
                symbol: "mic",
                title: "Microphone",
                value: micReady ? AudioInputDeviceManager.resolvedDisplayName(forUID: coordinator.store.preferences.selectedMicrophoneUID) : "Permission needed",
                detail: micReady ? (coordinator.store.preferences.selectedMicrophoneUID.isEmpty ? "Follows macOS Sound" : "Pinned in Settings") : "Allow microphone access",
                ready: micReady,
                cardFill: cardFill,
                cardStroke: cardStroke
            ) {
                if micReady {
                    selectedSection = .settings
                } else {
                    Task { _ = await coordinator.permissions.requestMicrophone() }
                }
            },
            HomeSetupTile(
                symbol: "doc.on.clipboard",
                title: "Delivery",
                value: axReady ? "Pastes at cursor" : "Copies to clipboard",
                detail: axReady ? "Accessibility allowed" : "Allow Accessibility to paste",
                ready: axReady,
                cardFill: cardFill,
                cardStroke: cardStroke
            ) {
                if axReady {
                    selectedSection = .settings
                } else {
                    coordinator.permissions.promptAccessibility()
                }
            }
        ]

        return VStack(alignment: .leading, spacing: 8) {
            Text("Setup")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    ForEach(tiles, id: \.title) { $0.frame(minWidth: 170, idealWidth: 220) }
                }
                VStack(spacing: 12) {
                    ForEach(tiles, id: \.title) { $0 }
                }
            }
        }
    }

    // MARK: - 5. Quick Test Scratchpad

    private var scratchpadSection: some View {
        @Bindable var bindableCoordinator = coordinator

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Quick test")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !coordinator.sandboxText.isEmpty {
                    Button("Clear") {
                        coordinator.sandboxText = ""
                    }
                    .buttonStyle(.borderless)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $bindableCoordinator.sandboxText)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .focused($sandboxFieldFocused)
                        .frame(minHeight: 72, maxHeight: 112)

                    if coordinator.sandboxText.isEmpty {
                        Text("Click here and hold \(coordinator.store.preferences.shortcut.pillGlyph) to test dictation, spoken numbers, or self-corrections...")
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 1)
                            .padding(.leading, 4)
                            .allowsHitTesting(false)
                    }
                }

                Text("Double-tap \(coordinator.store.preferences.shortcut.pillGlyph) to lock hands-free · Esc cancels with 5s Undo")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(cardFill, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(cardStroke, lineWidth: 1)
            }
        }
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct HomeStatTile: View {
    let label: String
    let value: String
    let unit: String?
    let cardFill: Color
    let cardStroke: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(-0.3)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardFill, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(cardStroke, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HomeSetupTile: View {
    let symbol: String
    let title: String
    let value: String
    let detail: String
    let ready: Bool
    let cardFill: Color
    let cardStroke: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).frame(width: 16, height: 16)
                    Text(title)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .opacity(hovering ? 1 : 0)
                        .offset(x: hovering ? 0 : -4)
                }
                .font(.callout)
                .foregroundStyle(.secondary)

                Text(value)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(ready ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(detail)
                        .foregroundStyle(ready ? Color.secondary : Color.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.callout)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Color.primary.opacity(0.06) : cardFill, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(cardStroke, lineWidth: 1)
            }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.2), value: hovering)
    }
}

private struct RecentAppRow: View {
    let record: HistoryRecord
    let onOpenHistory: () -> Void
    @State private var hovering = false
    @State private var copied = false
    @State private var appIcon: NSImage?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let appIcon {
                    Image(nsImage: appIcon).resizable()
                } else {
                    Image(systemName: "waveform")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 5, style: .continuous))
                }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(record.finalText.isEmpty ? "Recording interrupted" : record.finalText)
                    .lineLimit(2)
                    .foregroundStyle(record.finalText.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 5) {
                    Text(record.appName)
                    Text("·")
                    Text(record.timestamp, format: .relative(presentation: .named))
                    if record.wordsPerMinute > 0 {
                        Text("·")
                        Text("\(record.wordsPerMinute) wpm").monospacedDigit()
                    }
                    if record.asrLatencyMs > 0 {
                        Text("·")
                        Text("\(record.asrLatencyMs) ms").monospacedDigit()
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            if !record.finalText.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(record.finalText, forType: .string)
                    copied = true
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(copied ? Color.green : .secondary)
                .opacity(hovering || copied ? 1 : 0)
                .help("Copy dictation")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(hovering ? Color.primary.opacity(0.045) : Color.clear, in: .rect(cornerRadius: 9, style: .continuous))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.2), value: hovering)
        .animation(.smooth(duration: 0.2), value: copied)
        .contextMenu {
            if !record.finalText.isEmpty {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(record.finalText, forType: .string)
                }
            }
            Button("Show in History", action: onOpenHistory)
        }
        .task(id: record.appBundleID) {
            guard !record.appBundleID.isEmpty,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.appBundleID) else { return }
            appIcon = NSWorkspace.shared.icon(forFile: url.path)
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
        }
    }
}
