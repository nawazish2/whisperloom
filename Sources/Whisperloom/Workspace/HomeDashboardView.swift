import AppKit
import SwiftUI
import WhisperloomCore

struct HomeDashboardView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection
    var onOpenOnboarding: (() -> Void)? = nil

    @FocusState private var sandboxFieldFocused: Bool
    @State private var stageCopied = false

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    private var userFirstName: String? {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !full.isEmpty else { return nil }
        let first = full.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return first.count >= 2 ? first : nil
    }

    private var isListening: Bool {
        if case .listening = coordinator.phase { return true }
        return false
    }

    private var isProcessing: Bool {
        coordinator.phase.isRecordingOrBusy && !isListening
    }

    var body: some View {
        WorkspacePageContainer(spacing: 24) {
            editorialHeader

            if needsPermissionOrModelBanner {
                permissionBanner
            }

            liveStudioSoundstage

            architecturalMetricLedger

            recentTimelineSection
        }
        .onChange(of: sandboxFieldFocused) { _, focused in
            coordinator.isSandboxFocused = focused
        }
    }

    // MARK: - 1. Editorial Greeting & Liquid Glass Hardware Pill

    private var editorialHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greetingHeadline)
                    .font(.system(size: 27, weight: .semibold))
                    .tracking(-0.55)
                    .foregroundStyle(.primary)

                Text(greetingSubtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Button {
                selectedSection = .settings
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : Color.orange)
                        .frame(width: 6.5, height: 6.5)
                    Text(coordinator.store.preferences.selectedEngine.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain)
            .help("Change Neural Engine speech model")
        }
    }

    private var greetingHeadline: String {
        let base: String
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: base = "Good morning"
        case 12..<17: base = "Good afternoon"
        default: base = "Good evening"
        }
        if let name = userFirstName {
            return "\(base), \(name)"
        }
        return base
    }

    private var greetingSubtitle: String {
        let wpm = coordinator.store.averageWPM
        if wpm >= 66 {
            let mult = Double(wpm) / 44.0
            return String(format: "Speaking %.1f× faster than typing · 100%% private on Apple Silicon.", mult)
        }
        return "Hold \(coordinator.store.preferences.shortcut.pillGlyph) in any app to speak privately on your Mac's Neural Engine."
    }

    // MARK: - 2. Focused Action Banner (Only shown when a permission or model needs attention)

    private var needsPermissionOrModelBanner: Bool {
        let engine = coordinator.store.preferences.selectedEngine
        let modelMissing = engine.requiresDownload && !coordinator.isEngineInstalled(engine)
        return !coordinator.permissions.microphoneGranted
            || !coordinator.permissions.accessibilityGranted
            || modelMissing
            || coordinator.shortcutStatusError != nil
    }

    private var permissionBanner: some View {
        let engine = coordinator.store.preferences.selectedEngine
        let modelMissing = engine.requiresDownload && !coordinator.isEngineInstalled(engine)

        return HStack(spacing: 14) {
            Image(systemName: !coordinator.permissions.microphoneGranted ? "mic.slash.fill" : (modelMissing ? "arrow.down.circle.fill" : "hand.raised.fill"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 30, height: 30)
                .background(Color.orange.opacity(0.14), in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                if !coordinator.permissions.microphoneGranted {
                    Text("Microphone access required")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Allow microphone access so Whisperloom can capture voice locally while holding your shortcut.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else if modelMissing {
                    Text("\(engine.title) needs a one-time local download")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Install Core ML weights in Settings, or switch to built-in Apple Neural Dictation.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else if let shortcutErr = coordinator.shortcutStatusError {
                    Text("Shortcut conflict detected")
                        .font(.system(size: 13, weight: .semibold))
                    Text(shortcutErr)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Enable direct cursor pasting")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Grant Accessibility so Whisperloom pastes directly into Cursor, Slack, and Safari instead of clipboard-only.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 10)

            if !coordinator.permissions.microphoneGranted {
                Button("Allow Microphone") {
                    Task { _ = await coordinator.permissions.requestMicrophone() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else if modelMissing || coordinator.shortcutStatusError != nil {
                Button("Open Settings") {
                    selectedSection = .settings
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else {
                Button("Allow Accessibility") {
                    coordinator.permissions.promptAccessibility()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(WhisperloomTheme.sheetFill(scheme, theme: theme))
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.9)
                }
        }
    }

    // MARK: - 3. Unified Live Studio Soundstage (Centerpiece Hero + Interactive Test Stage)

    private var liveStudioSoundstage: some View {
        @Bindable var bindableCoordinator = coordinator

        return WhisperloomSurface(padding: 0, cornerRadius: 16, theme: theme) {
            VStack(alignment: .leading, spacing: 0) {
                // Top Telemetry Header Bar
                HStack(spacing: 10) {
                    if isListening {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                        Text("Listening")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.red)
                        Text(formatElapsed(coordinator.recordingElapsedSeconds))
                            .font(WhisperloomTheme.telemetry(12))
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    } else if isProcessing {
                        LiquidGlassShimmerBar()
                            .frame(width: 56, height: 4.5)
                        Text("Transcribing on Neural Engine...")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "waveform")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("Voice Studio")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if isListening {
                        CALayerWaveformView(
                            bands: coordinator.spectrumBands,
                            rms: coordinator.rmsEnergy,
                            barCount: 26,
                            barWidth: 2.1,
                            barSpacing: 2.0,
                            color: .systemRed,
                            style: .scrollingTrace
                        )
                        .frame(width: 118, height: 16)
                    } else if !coordinator.sandboxText.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(coordinator.sandboxText, forType: .string)
                                stageCopied = true
                            } label: {
                                Label(stageCopied ? "Copied" : "Copy", systemImage: stageCopied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(stageCopied ? WhisperloomTheme.emerald : .secondary)
                            }
                            .buttonStyle(.plain)

                            Button("Clear") {
                                coordinator.sandboxText = ""
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(coordinator.lastTelemetryBadge)
                            .font(WhisperloomTheme.telemetry(11))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 15)
                .padding(.bottom, 10)

                // Interactive Writing Canvas + Live Streaming Preview
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $bindableCoordinator.sandboxText)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .focused($sandboxFieldFocused)
                        .frame(minHeight: 86, maxHeight: 132)

                    if coordinator.sandboxText.isEmpty {
                        if isListening, !coordinator.liveTranscript.isEmpty {
                            let live = coordinator.liveTranscript
                            let sep = (live.confirmed.isEmpty || live.hypothesis.isEmpty) ? "" : " "
                            Text("\(Text(live.confirmed).foregroundStyle(.primary))\(sep)\(Text(live.hypothesis).foregroundStyle(.secondary))")
                                .font(.system(size: 15))
                                .lineSpacing(4)
                                .padding(.top, 1)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        } else {
                            Text("Click here or hold \(coordinator.store.preferences.shortcut.pillGlyph) to test live dictation, spoken numbers (\"85 percent\"), jargon (\"kubectl\"), or self-corrections (\"Tuesday, sorry, no, Thursday\")...")
                                .font(.system(size: 14.5))
                                .lineSpacing(4)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 1)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

                Rectangle()
                    .fill(WhisperloomTheme.hairline(scheme))
                    .frame(height: 0.75)

                // Tactile Studio Control Bar
                HStack(spacing: 12) {
                    if isListening {
                        WhisperloomPrimaryButton("Finish & Insert", icon: "stop.fill", isDestructiveActive: true) {
                            coordinator.toggleDictationFromUI()
                        }
                        Button("Cancel") {
                            coordinator.cancelActiveDictation()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    } else {
                        WhisperloomPrimaryButton("Dictate", icon: "mic.fill") {
                            coordinator.toggleDictationFromUI()
                        }
                        .disabled(isProcessing)
                    }

                    HStack(spacing: 5) {
                        KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                        Text("hold anywhere · double-tap locks")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    // Quick Inline Microphone Switcher
                    Menu {
                        Button {
                            coordinator.store.preferences.selectedMicrophoneUID = ""
                        } label: {
                            HStack {
                                Text("System Default")
                                if coordinator.store.preferences.selectedMicrophoneUID.isEmpty {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        Divider()
                        ForEach(coordinator.availableMicrophones) { mic in
                            Button {
                                coordinator.store.preferences.selectedMicrophoneUID = mic.id
                            } label: {
                                HStack {
                                    Text(mic.name)
                                    if coordinator.store.preferences.selectedMicrophoneUID == mic.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "mic")
                                .font(.system(size: 11))
                            Text(shortMicName)
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .capsule)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(WhisperloomTheme.recessed(scheme, theme: theme).opacity(0.45))
            }
        }
        .overlay {
            if isListening {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.42), lineWidth: 1.2)
            }
        }
        .task(id: stageCopied) {
            guard stageCopied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            stageCopied = false
        }
    }

    private var shortMicName: String {
        let uid = coordinator.store.preferences.selectedMicrophoneUID
        if !uid.isEmpty, let found = coordinator.availableMicrophones.first(where: { $0.id == uid }) {
            return found.name
        }
        return AudioInputDeviceManager.systemDefaultInput()?.name ?? "Default Mic"
    }

    // MARK: - 4. Architectural 4-Column Metric Ledger (Zero SaaS Box Clutter)

    private var architecturalMetricLedger: some View {
        let store = coordinator.store
        let sparkValues = last7DayWordVolumes()
        let medianMs = store.medianASRLatencyMs

        return Button {
            selectedSection = .insights
        } label: {
            WhisperloomSurface(padding: 0, cornerRadius: 15, theme: theme) {
                HStack(spacing: 0) {
                    ledgerCell(
                        label: "Words spoken",
                        value: store.totalWordsDictated.formatted(),
                        unit: nil,
                        sublabel: "\(store.history.count) sessions",
                        sparkline: sparkValues
                    )

                    verticalHairline

                    ledgerCell(
                        label: "Speaking pace",
                        value: store.averageWPM > 0 ? "\(store.averageWPM)" : "—",
                        unit: store.averageWPM > 0 ? "wpm" : nil,
                        sublabel: store.averageWPM > 0 ? String(format: "%.1f× vs 44 wpm typing", Double(store.averageWPM) / 44.0) : "vs 44 wpm keyboard",
                        sparkline: nil
                    )

                    verticalHairline

                    ledgerCell(
                        label: "Time saved",
                        value: store.formattedTimeSaved,
                        unit: nil,
                        sublabel: store.currentStreakDays > 0 ? "\(store.currentStreakDays)-day active streak" : "Start your streak today",
                        sparkline: nil
                    )

                    verticalHairline

                    ledgerCell(
                        label: "Neural speed",
                        value: medianMs > 0 ? "\(medianMs)" : "<85",
                        unit: "ms",
                        sublabel: "0% GPU · 16-core ANE",
                        sparkline: nil
                    )
                }
            }
        }
        .buttonStyle(.plain)
        .help("Open Insights")
    }

    private var verticalHairline: some View {
        Rectangle()
            .fill(WhisperloomTheme.hairline(scheme))
            .frame(width: 0.75)
            .padding(.vertical, 14)
    }

    private func ledgerCell(
        label: String,
        value: String,
        unit: String?,
        sublabel: String,
        sparkline: [Int]?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let sparkline {
                    Mini7DaySparkline(values: sparkline)
                        .frame(width: 38, height: 13)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(WhisperloomTheme.editorialNumber(26))
                    .tracking(-0.5)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Text(sublabel)
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func last7DayWordVolumes() -> [Int] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var buckets: [Date: Int] = [:]
        for rec in coordinator.store.history where rec.wordCount > 0 {
            let day = cal.startOfDay(for: rec.timestamp)
            buckets[day, default: 0] += rec.wordCount
        }
        return (0..<7).reversed().compactMap { offset in
            guard let d = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return buckets[d, default: 0]
        }
    }

    // MARK: - 5. Grouped Recent Activity Feed with Audio Playback

    private var recentTimelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent activity")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                if !coordinator.store.history.isEmpty {
                    Button {
                        selectedSection = .history
                    } label: {
                        HStack(spacing: 4) {
                            Text("All \(coordinator.store.history.count.formatted()) transcripts")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)

            if coordinator.store.history.isEmpty {
                WhisperloomSurface(padding: 28, cornerRadius: 15, theme: theme) {
                    HStack(spacing: 16) {
                        AcousticRingsEmblem(icon: "waveform")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your local voice timeline starts here")
                                .font(.system(size: 14.5, weight: .semibold))
                            Text("Hold \(coordinator.store.preferences.shortcut.pillGlyph) in Cursor, Slack, Notes, or Safari. Transcripts and replayable audio clips stay 100% on this Mac.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                WhisperloomSurface(padding: 4, cornerRadius: 15, theme: theme) {
                    VStack(spacing: 0) {
                        let recent = Array(coordinator.store.history.prefix(6))
                        ForEach(Array(recent.enumerated()), id: \.element.id) { idx, record in
                            if idx > 0 {
                                Rectangle()
                                    .fill(WhisperloomTheme.hairline(scheme))
                                    .frame(height: 0.75)
                                    .padding(.leading, 48)
                                    .padding(.trailing, 12)
                            }
                            RecentActivityRow(record: record) {
                                selectedSection = .history
                            }
                        }
                    }
                }
            }
        }
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct Mini7DaySparkline: View {
    let values: [Int]

    var body: some View {
        let peak = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(Array(values.enumerated()), id: \.offset) { idx, val in
                let ratio = val > 0 ? max(0.22, CGFloat(val) / CGFloat(peak)) : 0.14
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(val > 0 ? Color.accentColor.opacity(idx == values.count - 1 ? 1.0 : 0.55) : Color.primary.opacity(0.12))
                    .frame(width: 3.2, height: max(2, 13 * ratio))
            }
        }
    }
}

private struct RecentActivityRow: View {
    let record: HistoryRecord
    let onOpenHistory: () -> Void

    @State private var hovering = false
    @State private var copied = false

    private var isPlaying: Bool {
        guard let f = record.vaultAudioFile else { return false }
        return VaultAudioPlayer.shared.playingFilename == f
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AppIconBadge(bundleID: record.appBundleID, size: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(record.finalText.isEmpty ? "Recording interrupted" : record.finalText)
                    .font(.system(size: 13.5))
                    .lineSpacing(2.5)
                    .lineLimit(2)
                    .foregroundStyle(record.finalText.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text(record.appName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text(record.timestamp, format: .relative(presentation: .named))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)

                    if record.wordsPerMinute > 0 {
                        Text("\(record.wordsPerMinute) wpm")
                            .font(WhisperloomTheme.telemetry(11))
                            .foregroundStyle(.tertiary)
                    }

                    if record.asrLatencyMs > 0 {
                        Text("\(record.asrLatencyMs) ms")
                            .font(WhisperloomTheme.telemetry(11))
                            .foregroundStyle(.tertiary)
                    }
                }
                .lineLimit(1)
            }

            HStack(spacing: 4) {
                if let audioFile = record.vaultAudioFile {
                    Button {
                        VaultAudioPlayer.shared.toggle(filename: audioFile)
                    } label: {
                        Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isPlaying ? Color.accentColor : .secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(isPlaying ? 0.10 : 0.05), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering || isPlaying ? 1 : 0)
                    .help(isPlaying ? "Stop audio" : "Replay voice recording")
                }

                if !record.finalText.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(record.finalText, forType: .string)
                        copied = true
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .medium))
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(copied ? WhisperloomTheme.emerald : .secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.05), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering || copied ? 1 : 0)
                    .help("Copy transcript")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(hovering ? Color.primary.opacity(0.04) : Color.clear, in: .rect(cornerRadius: 11, style: .continuous))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.16), value: hovering)
        .contextMenu {
            if !record.finalText.isEmpty {
                Button("Copy Transcript") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(record.finalText, forType: .string)
                }
            }
            if let audioFile = record.vaultAudioFile {
                Button(isPlaying ? "Stop Audio" : "Play Voice Clip") {
                    VaultAudioPlayer.shared.toggle(filename: audioFile)
                }
            }
            Button("Edit & Teach in History", action: onOpenHistory)
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
        }
    }
}
