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
        ("App", [.settings])
    ]

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<WorkspaceSection?>(
                get: { selectedSection },
                set: { if let next = $0 { selectedSection = next } }
            )) {
                ForEach(Array(Self.sidebarSections.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group.items) { section in
                            HStack(spacing: 8) {
                                Label(section.title, systemImage: section.icon)
                                Spacer(minLength: 4)
                                if section == .meetings && coordinator.meetings.isRecording {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .tag(section)
                        }
                    } header: {
                        if let title = group.title {
                            Text(title)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(coordinator.permissions.coreDictationReady ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)

                    Text(String(format: "%.0f MB", coordinator.footprintMB))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Spacer()

                    KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 214, max: 260)
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                pageCanvasBackground

                detailContent
                    .id(selectedSection)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let learned = coordinator.lastLearnedBanner {
                    learnedToast(learned)
                        .padding(22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: selectedSection)
            .animation(WhisperloomTheme.springSmooth, value: coordinator.lastLearnedBanner)
            .navigationTitle(selectedSection.title)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 800, minHeight: 540)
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

    @ViewBuilder
    private var pageCanvasBackground: some View {
        switch coordinator.store.preferences.appearanceTheme {
        case .system:
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
        case .dark:
            WhisperloomTheme.canvas(.dark).ignoresSafeArea()
        case .archivalPaper:
            Color(red: 248 / 255, green: 245 / 255, blue: 238 / 255).ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .home:
            HomeDashboardView(coordinator: coordinator, selectedSection: $selectedSection)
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
