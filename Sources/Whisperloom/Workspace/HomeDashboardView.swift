import AppKit
import SwiftUI
import WhisperloomCore

struct HomeDashboardView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection
    @FocusState private var sandboxFieldFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                heroHeader

                if !coordinator.permissions.coreDictationReady {
                    permissionsStrip
                }

                editorialStatsStrip

                scratchpadSheet

                recentTimeline
            }
            .padding(.horizontal, 40)
            .padding(.top, 42)
            .padding(.bottom, 36)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onChange(of: sandboxFieldFocused) { _, focused in
            coordinator.isSandboxFocused = focused
        }
    }

    // MARK: - 1. Editorial Serif Hero

    private var heroHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(greetingHeadline)
                    .font(WhisperloomTheme.displayTitle(30))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                HStack(spacing: 7) {
                    Text("Hold \(coordinator.store.preferences.shortcut.pillGlyph) anywhere to dictate")
                    Text("·")
                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                    Text(coordinator.store.preferences.selectedEngine.title)
                }
                .font(.system(size: 12.5))
                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            }

            Spacer(minLength: 12)

            WhisperloomPrimaryButton(
                coordinator.phase.isRecordingOrBusy ? "Stop" : "Dictate",
                icon: coordinator.phase.isRecordingOrBusy ? "stop.fill" : "mic.fill",
                isDestructiveActive: coordinator.phase.isRecordingOrBusy
            ) {
                coordinator.toggleDictationFromUI()
            }
        }
    }

    private var greetingHeadline: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        default: return "Speak freely."
        }
    }

    // MARK: - 2. Unified Editorial WPM Stats Strip

    private var editorialStatsStrip: some View {
        let store = coordinator.store
        let multiplier = store.speedMultiplierVsTyping

        return WhisperloomSurface(padding: 0, cornerRadius: 16) {
            HStack(spacing: 0) {
                statColumn(
                    title: "Speaking speed",
                    number: store.averageWPM > 0 ? "\(store.averageWPM)" : "—",
                    unit: store.averageWPM > 0 ? "WPM" : "",
                    caption: multiplier >= 1.2
                        ? String(format: "%.1f× faster than typing", multiplier)
                        : "vs 44 WPM typing"
                )

                statDivider

                statColumn(
                    title: "Words dictated",
                    number: store.totalWordsDictated.formatted(),
                    unit: "",
                    caption: store.wordsToday > 0 ? "\(store.wordsToday.formatted()) today" : "Private & local"
                )

                statDivider

                statColumn(
                    title: "Time saved",
                    number: store.formattedTimeSaved,
                    unit: "",
                    caption: store.medianASRLatencyMs > 0 ? "\(store.medianASRLatencyMs) ms median" : "Neural Engine"
                )

                statDivider

                statColumn(
                    title: "Streak",
                    number: "\(store.currentStreakDays)",
                    unit: store.currentStreakDays == 1 ? "day" : "days",
                    caption: store.lastUtteranceWPM > 0 ? "Last · \(store.lastUtteranceWPM) WPM" : "\(store.history.count) sessions"
                )
            }
            .padding(.vertical, 16)
        }
    }

    private func statColumn(title: String, number: String, unit: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(number)
                    .font(WhisperloomTheme.editorialNumber(25))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }
            }

            Text(caption)
                .font(.system(size: 10.5))
                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(WhisperloomTheme.hairline(scheme))
            .frame(width: 0.6, height: 46)
    }

    // MARK: - 3. Permissions Banner (Only When Needed)

    private var permissionsStrip: some View {
        WhisperloomSurface(padding: 15, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Circle().fill(WhisperloomTheme.accent).frame(width: 6, height: 6)
                    Text("Finish macOS setup")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                }

                if !coordinator.permissions.microphoneGranted {
                    HStack {
                        Text("Allow Microphone access to capture your voice while holding \(coordinator.store.preferences.shortcut.pillGlyph).")
                            .font(.system(size: 12))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        Spacer()
                        Button("Allow Microphone") {
                            Task { _ = await coordinator.permissions.requestMicrophone() }
                        }
                        .controlSize(.small)
                    }
                }

                if !coordinator.permissions.accessibilityGranted {
                    HStack {
                        Text("Allow Accessibility so \(coordinator.store.preferences.shortcut.pillGlyph) works globally and pastes into any app.")
                            .font(.system(size: 12))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        Spacer()
                        Button("Enable Accessibility") {
                            coordinator.permissions.promptAccessibility()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - 4. Serene Writing Sheet (Scratchpad)

    private var scratchpadSheet: some View {
        @Bindable var bindableCoordinator = coordinator

        return WhisperloomSurface(padding: 20, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Scratchpad")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                    Spacer()

                    if coordinator.phase.isRecordingOrBusy {
                        CALayerWaveformView(
                            bands: coordinator.spectrumBands,
                            barCount: 20,
                            barWidth: 2.2,
                            barSpacing: 2.0,
                            color: NSColor(WhisperloomTheme.accent)
                        )
                        .frame(width: 96, height: 16)
                    } else if !coordinator.sandboxText.isEmpty {
                        Button("Clear") {
                            coordinator.sandboxText = ""
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $bindableCoordinator.sandboxText)
                        .font(.system(size: 14.5))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .focused($sandboxFieldFocused)
                        .frame(minHeight: 86, maxHeight: 132)

                    if coordinator.sandboxText.isEmpty {
                        Text("Click here and hold \(coordinator.store.preferences.shortcut.pillGlyph) to speak a thought. Highlight any text and speak an edit to use Command Mode.")
                            .font(.system(size: 14.5, design: .serif))
                            .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                            .padding(.top, 1)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

                Rectangle()
                    .fill(WhisperloomTheme.hairline(scheme))
                    .frame(height: 0.5)

                HStack(spacing: 10) {
                    Text("Double-tap \(coordinator.store.preferences.shortcut.pillGlyph) to lock · Esc to cancel")
                        .font(.system(size: 11))
                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))

                    Spacer()

                    if !coordinator.isEngineInstalled(.parakeetV3ANE) {
                        Button("Install Parakeet v3") {
                            selectedSection = .settings
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(WhisperloomTheme.accent)
                    }
                }
            }
        }
    }

    // MARK: - 5. Hover-Clean Recent Timeline

    private var recentTimeline: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                Spacer()

                if !coordinator.store.history.isEmpty {
                    Button("See all") {
                        selectedSection = .history
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }
            }

            if coordinator.store.history.isEmpty {
                WhisperloomSurface(padding: 20, cornerRadius: 14) {
                    HStack(spacing: 14) {
                        AcousticRingsEmblem(icon: "mic")
                            .scaleEffect(0.65)
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Your words stay on this Mac.")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                            Text("Hold \(coordinator.store.preferences.shortcut.pillGlyph) in any app to dictate. Recent transcripts appear here for instant copy.")
                                .font(.system(size: 12))
                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        }
                    }
                }
            } else {
                WhisperloomSurface(padding: 0, cornerRadius: 14) {
                    VStack(spacing: 0) {
                        ForEach(Array(coordinator.store.history.prefix(6).enumerated()), id: \.element.id) { idx, record in
                            if idx > 0 {
                                Rectangle()
                                    .fill(WhisperloomTheme.hairline(scheme))
                                    .frame(height: 0.5)
                                    .padding(.leading, 16)
                            }
                            RecentDictationRow(record: record)
                        }
                    }
                }
            }
        }
    }
}

private struct RecentDictationRow: View {
    @Environment(\.colorScheme) private var scheme
    let record: HistoryRecord
    @State private var isHovered = false
    @State private var justCopied = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(record.finalText.isEmpty ? "Recording interrupted" : record.finalText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(record.finalText.isEmpty ? WhisperloomTheme.secondaryInk(scheme) : WhisperloomTheme.primaryInk(scheme))
                    .lineLimit(2)

                HStack(spacing: 7) {
                    Text(record.appName)
                    Text("·")
                    Text(record.timestamp.formatted(date: .omitted, time: .shortened))
                    if record.wordsPerMinute > 0 {
                        Text("·")
                        Text("\(record.wordsPerMinute) WPM")
                            .monospacedDigit()
                    }
                    if record.asrLatencyMs > 0 {
                        Text("·")
                        Text("\(record.asrLatencyMs) ms")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
            }

            Spacer()

            if !record.finalText.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(record.finalText, forType: .string)
                    justCopied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        justCopied = false
                    }
                } label: {
                    Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(justCopied ? WhisperloomTheme.emerald : WhisperloomTheme.secondaryInk(scheme))
                        .frame(width: 26, height: 26)
                        .background(WhisperloomTheme.recessed(scheme), in: .circle)
                }
                .buttonStyle(.plain)
                .opacity(isHovered || justCopied ? 1 : 0.25)
                .help("Copy")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(isHovered ? WhisperloomTheme.recessed(scheme) : Color.clear)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}
