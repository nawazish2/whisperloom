import SwiftUI
import WhisperloomCore

struct WorkspaceRootView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection
    @State private var showOnboarding = false

    private let mainNav: [WorkspaceSection] = [.home, .history, .vocabulary, .styles, .meetings, .files]

    var body: some View {
        HStack(spacing: 0) {
            sidebarRail
                .frame(width: 214)

            Rectangle()
                .fill(WhisperloomTheme.hairline(scheme))
                .frame(width: 0.6)

            ZStack(alignment: .bottomTrailing) {
                AmbientCanvasBackground()

                detailContent
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)

                if let learned = coordinator.lastLearnedBanner {
                    learnedToast(learned)
                        .padding(22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .animation(WhisperloomTheme.springSmooth, value: coordinator.lastLearnedBanner)
        }
        .frame(minWidth: 820, minHeight: 560)
        .ignoresSafeArea(.all, edges: .top)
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

    // MARK: - Bespoke Monochrome & Vermilion Sidebar (Zero Stock Blue, Proper 46pt Traffic Light Clearance)

    private var sidebarRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Wordmark placed cleanly below macOS traffic lights
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(WhisperloomTheme.accentSoft)
                        .frame(width: 26, height: 26)
                    Image(systemName: "waveform")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WhisperloomTheme.accent)
                }

                Text("Whisperloom")
                    .font(WhisperloomTheme.displayTitle(19))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 46)
            .padding(.bottom, 20)

            VStack(spacing: 3) {
                ForEach(mainNav) { section in
                    StudioNavRow(
                        section: section,
                        isSelected: selectedSection == section,
                        showLiveDot: section == .meetings && coordinator.meetings.isRecording
                    ) {
                        withAnimation(WhisperloomTheme.springFast) {
                            selectedSection = section
                        }
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            VStack(spacing: 10) {
                StudioNavRow(
                    section: .settings,
                    isSelected: selectedSection == .settings,
                    showLiveDot: false
                ) {
                    withAnimation(WhisperloomTheme.springFast) {
                        selectedSection = .settings
                    }
                }
                .padding(.horizontal, 10)

                Rectangle()
                    .fill(WhisperloomTheme.hairline(scheme))
                    .frame(height: 0.5)
                    .padding(.horizontal, 14)

                HStack(spacing: 8) {
                    Circle()
                        .fill(coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : WhisperloomTheme.accent)
                        .frame(width: 6, height: 6)

                    Text(String(format: "%.0f MB", coordinator.footprintMB))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                    Spacer()

                    KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
        }
        .background(WhisperloomTheme.sidebar(scheme))
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .home:
            HomeDashboardView(coordinator: coordinator, selectedSection: $selectedSection)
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
            Circle()
                .fill(WhisperloomTheme.accent)
                .frame(width: 6, height: 6)
            Text("Learned \"\(entry.spoken)\" → \"\(entry.replacement)\"")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            Capsule(style: .continuous)
                .fill(WhisperloomTheme.cardTop(scheme))
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.6)
                }
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }
}

private struct StudioNavRow: View {
    @Environment(\.colorScheme) private var scheme
    let section: WorkspaceSection
    let isSelected: Bool
    let showLiveDot: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(isSelected ? WhisperloomTheme.accent : Color.clear)
                    .frame(width: 2.5, height: 14)

                Image(systemName: section.icon)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? WhisperloomTheme.primaryInk(scheme) : WhisperloomTheme.secondaryInk(scheme))
                    .frame(width: 18)

                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? WhisperloomTheme.primaryInk(scheme) : WhisperloomTheme.secondaryInk(scheme))

                Spacer()

                if showLiveDot {
                    Circle()
                        .fill(WhisperloomTheme.accent)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 10)
            .padding(.vertical, 7.5)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(rowFill)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.5)
                        }
                    }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }

    private var rowFill: Color {
        if isSelected {
            return scheme == .dark ? Color.white.opacity(0.075) : Color.white.opacity(0.85)
        }
        if isHovered {
            return scheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.03)
        }
        return .clear
    }
}
