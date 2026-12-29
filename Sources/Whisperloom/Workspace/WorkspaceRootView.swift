import SwiftUI
import WhisperloomCore

struct WorkspaceRootView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection
    @State private var showOnboarding = false

    private static let sidebarSections: [(title: String?, items: [WorkspaceSection])] = [
        (nil, [.home, .insights, .history, .meetings, .files]),
        ("Personalize", [.vocabulary, .styles]),
        ("System", [.settings])
    ]

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<WorkspaceSection?>(
                get: { selectedSection },
                set: { if let next = $0 { selectedSection = next } }
            )) {
                ForEach(Array(Self.sidebarSections.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group.items) { section in
                            sidebarRow(for: section)
                                .tag(section)
                        }
                    } header: {
                        if let title = group.title {
                            Text(title)
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top, spacing: 0) {
                sidebarBrandHeader
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                sidebarSiliconFooter
            }
            .navigationSplitViewColumnWidth(min: 204, ideal: 224, max: 260)
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                WhisperloomTheme.canvas(scheme, theme: theme)
                    .ignoresSafeArea()

                detailContent
                    .id(selectedSection)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let learned = coordinator.lastLearnedBanner {
                    learnedToast(learned)
                        .padding(24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.20), value: selectedSection)
            .animation(WhisperloomTheme.springSmooth, value: coordinator.lastLearnedBanner)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 840, minHeight: 560)
        .onExitCommand {
            if coordinator.phase.isRecordingOrBusy {
                coordinator.cancelActiveDictation()
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingSheetView(coordinator: coordinator)
        }
        .onAppear {
            coordinator.syncShortcutAndPermissions()
            if !coordinator.store.preferences.hasCompletedOnboarding && !coordinator.permissions.coreDictationReady {
                showOnboarding = true
            }
        }
    }

    // MARK: - Sidebar Chrome

    private var sidebarBrandHeader: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(0.15))
                    .frame(width: 26, height: 26)
                Image(systemName: coordinator.phase.isRecordingOrBusy ? "waveform.circle.fill" : "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(coordinator.phase.isRecordingOrBusy ? Color.red : Color.accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Whisperloom")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(shortEngineLabel)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var shortEngineLabel: String {
        switch coordinator.store.preferences.selectedEngine {
        case .parakeetUltraANE: "Parakeet Ultra · ANE"
        case .parakeetV3ANE: "Parakeet v3 · ANE"
        case .parakeetV2ANE: "Parakeet v2 · ANE"
        case .parakeet110mANE: "Parakeet 110M · ANE"
        case .appleDictationANE: "Apple Dictation"
        case .appleSpeechANE: "SpeechAnalyzer"
        }
    }

    @ViewBuilder
    private func sidebarRow(for section: WorkspaceSection) -> some View {
        HStack(spacing: 8) {
            Label(section.title, systemImage: section.icon)
                .font(.system(size: 13))

            Spacer(minLength: 4)

            if section == .meetings && coordinator.meetings.isRecording {
                Circle()
                    .fill(Color.red)
                    .frame(width: 6.5, height: 6.5)
            } else if section == .vocabulary && !coordinator.pendingSuggestions.isEmpty {
                Text("\(coordinator.pendingSuggestions.count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1)
                    .background(Color.accentColor, in: .capsule)
            } else if section == .history && !coordinator.store.history.isEmpty {
                Text("\(min(coordinator.store.history.count, 999))")
                    .font(.system(size: 11, design: .rounded).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var sidebarSiliconFooter: some View {
        Button {
            if coordinator.permissions.coreDictationReady {
                selectedSection = .settings
            } else {
                showOnboarding = true
            }
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : Color.orange)
                    .frame(width: 6.5, height: 6.5)

                VStack(alignment: .leading, spacing: 1) {
                    Text(coordinator.permissions.coreDictationReady ? "Neural Engine ready" : "Finish setup")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(String(format: "%.0f MB · 0%% GPU", max(coordinator.footprintMB, 35)))
                        .font(WhisperloomTheme.telemetry(10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Detail Router

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .home:
            HomeDashboardView(
                coordinator: coordinator,
                selectedSection: $selectedSection,
                onOpenOnboarding: { showOnboarding = true }
            )
        case .insights:
            InsightsWorkspaceView(coordinator: coordinator)
        case .history:
            HistoryWorkspaceView(coordinator: coordinator)
        case .vocabulary:
            VocabularyWorkspaceView(coordinator: coordinator)
        case .styles:
            StylesWorkspaceView(coordinator: coordinator)
        case .meetings:
            MeetingsWorkspaceView(coordinator: coordinator)
        case .files:
            MediaStudioWorkspaceView(coordinator: coordinator)
        case .settings:
            SettingsWorkspaceView(coordinator: coordinator, onOpenOnboarding: { showOnboarding = true })
        }
    }

    private func learnedToast(_ entry: VocabularyEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
            Text("Learned \"\(entry.spoken)\" -> \"\(entry.replacement)\"")
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
