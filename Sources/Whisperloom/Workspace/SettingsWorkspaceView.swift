import SwiftUI
import WhisperloomCore

struct SettingsWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    var onOpenOnboarding: (() -> Void)? = nil

    @State private var launchAtLogin = LaunchAtLoginManager.isEnabled
    @State private var newBlockedBundle = ""
    @State private var showAdvanced = false

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    var body: some View {
        @Bindable var store = coordinator.store

        WorkspacePageContainer(spacing: 24) {
            WorkspacePageHeader(
                "Settings",
                subtitle: "Configure your Apple Neural Engine speech model, global trigger, HUD surface, and privacy rules."
            )

            // 1. Visual Surface & Theme Studio Pickers
            VStack(alignment: .leading, spacing: 10) {
                Text("HUD surface")
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 2)

                HStack(spacing: 12) {
                    ForEach(HUDSurfaceStyle.allCases) { style in
                        HUDStylePreviewCard(
                            style: style,
                            isSelected: store.preferences.hudStyle == style,
                            theme: theme
                        ) {
                            withAnimation(WhisperloomTheme.springFast) {
                                store.preferences.hudStyle = style
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Workspace theme")
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 2)

                HStack(spacing: 12) {
                    ForEach(AppearanceTheme.allCases) { item in
                        ThemeSwatchCard(
                            appearance: item,
                            isSelected: store.preferences.appearanceTheme == item
                        ) {
                            withAnimation(.smooth(duration: 0.2)) {
                                store.preferences.appearanceTheme = item
                            }
                        }
                    }
                }
            }

            // 2. Apple Neural Engine Speech Models
            sectionGroup("Speech model") {
                ForEach(Array(EngineKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                    if idx > 0 {
                        rowDivider(leading: 46)
                    }
                    engineRow(kind: kind, selected: store.preferences.selectedEngine == kind)
                }

                if let progress = coordinator.installProgress {
                    rowDivider(leading: 16)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(progress.statusText)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(progress.fraction * 100))%")
                                .font(WhisperloomTheme.telemetry(11.5))
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: progress.fraction)
                    }
                    .padding(16)
                }

                if let err = coordinator.installError {
                    rowDivider(leading: 16)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                        .padding(16)
                }
            }

            // 3. Core Trigger & Input
            sectionGroup("Input & behavior") {
                settingRow("Dictation shortcut", icon: "command", tint: .accentColor) {
                    Picker("", selection: $store.preferences.shortcut) {
                        ForEach(TriggerShortcut.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                    .onChange(of: store.preferences.shortcut) {
                        coordinator.syncShortcutAndPermissions()
                    }
                }

                rowDivider()

                settingRow("Microphone", icon: "mic.fill", tint: .pink) {
                    Picker("", selection: $store.preferences.selectedMicrophoneUID) {
                        Text("Automatic (\(AudioInputDeviceManager.systemDefaultInput()?.name ?? "System Default"))").tag("")
                        ForEach(coordinator.availableMicrophones) { mic in
                            Text(mic.name).tag(mic.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }

                rowDivider()

                toggleRow("Double-tap shortcut to lock hands-free", icon: "lock.open.rotation", tint: .indigo, isOn: $store.preferences.doubleTapLock)
                    .onChange(of: store.preferences.doubleTapLock) {
                        coordinator.syncShortcutAndPermissions()
                    }

                rowDivider()

                toggleRow("Launch Whisperloom at login", icon: "power", tint: WhisperloomTheme.emerald, isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        _ = LaunchAtLoginManager.setEnabled(enabled)
                    }
            }

            // 4. Intelligence & Silicon Budget
            sectionGroup("Intelligence & memory") {
                toggleRow("Live progressive ANE streaming", icon: "bolt.fill", tint: .orange, isOn: $store.preferences.enableLiveProgressiveANE)

                rowDivider()

                toggleRow("CTC acoustic phrase booster for custom jargon", icon: "waveform.badge.magnifyingglass", tint: .accentColor, isOn: $store.preferences.useAcousticPhraseBooster)

                rowDivider()

                toggleRow("Learn from post-paste edits locally", icon: "sparkles", tint: .purple, isOn: $store.preferences.enableImplicitAXLearning)

                rowDivider()

                settingRow("Silicon memory policy", icon: "memorychip", tint: .teal) {
                    Picker("", selection: $store.preferences.memoryPolicy) {
                        ForEach(MemoryPolicy.allCases) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }

                rowDivider()

                settingRow("Current process footprint", icon: "gauge.with.needle", tint: .secondary) {
                    HStack(spacing: 10) {
                        Text(String(format: "%.1f MB · 0%% GPU", max(coordinator.footprintMB, 35)))
                            .font(WhisperloomTheme.telemetry(12))
                            .foregroundStyle(.secondary)
                        if coordinator.isANEWeightsLoaded {
                            Button("Evict Now") {
                                coordinator.evictModelsNow()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            // 5. Privacy & Permissions
            sectionGroup("Privacy & permissions") {
                settingRow("System permissions", icon: "checkmark.shield.fill", tint: coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : .orange) {
                    HStack(spacing: 8) {
                        Text(coordinator.permissions.coreDictationReady ? "All permissions active" : "Permission needed")
                            .font(.system(size: 12.5))
                            .foregroundStyle(coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : .orange)
                        if let onOpenOnboarding {
                            Button("Setup Guide") {
                                onOpenOnboarding()
                            }
                            .controlSize(.small)
                        }
                    }
                }

                rowDivider(leading: 16)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Learning blocklist (secure password fields are always skipped automatically)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        TextField("Bundle ID (e.g. com.1password.1password)", text: $newBlockedBundle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .rect(cornerRadius: 8, style: .continuous))

                        Button("Block App") {
                            let trimmed = newBlockedBundle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty, !store.preferences.blockedBundleIDs.contains(trimmed) else { return }
                            store.preferences.blockedBundleIDs.append(trimmed)
                            newBlockedBundle = ""
                        }
                        .controlSize(.small)
                    }

                    if !store.preferences.blockedBundleIDs.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(store.preferences.blockedBundleIDs, id: \.self) { id in
                                    HStack(spacing: 5) {
                                        Text(id)
                                            .font(WhisperloomTheme.telemetry(10.5))
                                            .foregroundStyle(.secondary)
                                        Button {
                                            store.preferences.blockedBundleIDs.removeAll { $0 == id }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .capsule)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }

            // 6. Advanced Delivery & Audio Controls (Cleanly tucked under Advanced per Spec Section 8)
            WhisperloomSurface(padding: 0, cornerRadius: 15, theme: theme) {
                VStack(spacing: 0) {
                    Button {
                        withAnimation(.smooth(duration: 0.2)) {
                            showAdvanced.toggle()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            SettingSymbolBadge("slider.horizontal.3", tint: .secondary)
                            Text("Advanced audio & paste options")
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    if showAdvanced {
                        rowDivider()
                        toggleRow("Tactile start & finish sound cues", icon: "speaker.wave.2.fill", tint: .blue, isOn: $store.preferences.enableAcousticFoley)
                        rowDivider()
                        toggleRow("Mute system audio while dictating", icon: "speaker.slash.fill", tint: .secondary, isOn: $store.preferences.muteSystemAudioWhileDictating)
                        rowDivider()
                        toggleRow("Whisper mode auto-gain in quiet rooms", icon: "waveform.path.ecg", tint: .mint, isOn: $store.preferences.enableWhisperAutoGain)
                        rowDivider()
                        toggleRow("Direct zero-clipboard insertion in native Cocoa apps", icon: "cursorarrow.rays", tint: .cyan, isOn: $store.preferences.preferDirectAXInsert)
                        rowDivider()
                        toggleRow("Restore previous clipboard after Cmd+V paste", icon: "doc.on.clipboard", tint: .accentColor, isOn: $store.preferences.preserveClipboard)
                        rowDivider()
                        toggleRow("Auto-send Return in terminals (Ghostty, Terminal, iTerm2, Warp)", icon: "return", tint: WhisperloomTheme.emerald, isOn: $store.preferences.enableAutoSendReturn)
                        rowDivider()
                        toggleRow("Detect active calls (Zoom, Meet, Teams, FaceTime)", icon: "video.fill", tint: .orange, isOn: $store.preferences.enableMeetingDetection)
                            .onChange(of: store.preferences.enableMeetingDetection) {
                                coordinator.syncMeetingDetectionSetting()
                            }
                        rowDivider()
                        toggleRow("Command Mode when text is highlighted", icon: "wand.and.stars", tint: .purple, isOn: $store.preferences.enableCommandMode)
                        rowDivider()
                        toggleRow("Apple Intelligence disfluency polish (optional)", icon: "apple.intelligence", tint: .pink, isOn: $store.preferences.enableGuardedAIRewrite)
                    }
                }
            }
        }
        .onAppear {
            coordinator.refreshMicrophones()
        }
    }

    // MARK: - Helpers

    private func sectionGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .padding(.horizontal, 2)

            WhisperloomSurface(padding: 0, cornerRadius: 15, theme: theme) {
                VStack(spacing: 0) {
                    content()
                }
            }
        }
    }

    private func rowDivider(leading: CGFloat = 52) -> some View {
        Rectangle()
            .fill(WhisperloomTheme.hairline(scheme))
            .frame(height: 0.75)
            .padding(.leading, leading)
    }

    private func settingRow<Control: View>(
        _ title: String,
        icon: String,
        tint: Color,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 11) {
            SettingSymbolBadge(icon, tint: tint)
            Text(title)
                .font(.system(size: 13))
            Spacer()
            control()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10.5)
    }

    private func toggleRow(
        _ title: String,
        icon: String,
        tint: Color,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 11) {
            SettingSymbolBadge(icon, tint: tint)
            Text(title)
                .font(.system(size: 13))
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10.5)
    }

    private func engineRow(kind: EngineKind, selected: Bool) -> some View {
        let installed = coordinator.isEngineInstalled(kind)
        let isInstalling = coordinator.installProgress?.engine == kind

        return HStack(spacing: 12) {
            Button {
                if installed {
                    coordinator.store.preferences.selectedEngine = kind
                } else {
                    coordinator.downloadAndActivate(kind)
                }
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(selected ? Color.accentColor : WhisperloomTheme.hairline(scheme), lineWidth: 1.5)
                        .frame(width: 17, height: 17)
                    if selected {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 8.5, height: 8.5)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(kind.title)
                        .font(.system(size: 13.5, weight: .semibold))
                    if kind == .parakeetUltraANE {
                        Text("Recommended")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(WhisperloomTheme.accentSoft, in: .capsule)
                    }
                }
                Text(kind.badge)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if installed {
                if kind.requiresDownload {
                    Menu {
                        Button("Use Model") {
                            coordinator.store.preferences.selectedEngine = kind
                        }
                        Divider()
                        Button("Delete Weights", role: .destructive) {
                            coordinator.removeDownloadedEngine(kind)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11))
                            Text("Ready")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(WhisperloomTheme.emerald)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else {
                    Text("System")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            } else {
                Button(isInstalling ? "Installing..." : "Get (\(kind.approximateSizeLabel))") {
                    coordinator.downloadAndActivate(kind)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .disabled(coordinator.installProgress != nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Visual Schematic Cards for HUD Style & Theme

private struct HUDStylePreviewCard: View {
    @Environment(\.colorScheme) private var scheme
    let style: HUDSurfaceStyle
    let isSelected: Bool
    let theme: AppearanceTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                // Miniature Display Schematic
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(WhisperloomTheme.recessed(scheme, theme: theme))

                    switch style {
                    case .notchFusion:
                        VStack(spacing: 0) {
                            UnevenRoundedRectangle(
                                topLeadingRadius: 0,
                                bottomLeadingRadius: 8,
                                bottomTrailingRadius: 8,
                                topTrailingRadius: 0,
                                style: .continuous
                            )
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 72, height: 15)
                            .overlay {
                                HStack(spacing: 4) {
                                    Circle().fill(Color.red).frame(width: 3.5, height: 3.5)
                                    Capsule().fill(Color.white.opacity(0.75)).frame(width: 24, height: 2.5)
                                }
                            }
                            Spacer()
                        }

                    case .caretCapsule:
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Color.accentColor)
                                .frame(width: 2, height: 18)
                            Capsule()
                                .fill(Color.primary.opacity(0.82))
                                .frame(width: 54, height: 15)
                                .overlay {
                                    HStack(spacing: 2) {
                                        ForEach(0..<5, id: \.self) { i in
                                            Capsule()
                                                .fill(Color.white.opacity(0.85))
                                                .frame(width: 1.8, height: i % 2 == 0 ? 7 : 4)
                                        }
                                    }
                                }
                        }

                    case .minimalBottom:
                        VStack(spacing: 4) {
                            Spacer()
                            Capsule()
                                .fill(Color.primary.opacity(0.84))
                                .frame(width: 56, height: 14)
                                .overlay {
                                    HStack(spacing: 2) {
                                        Circle().fill(Color.red).frame(width: 3.5, height: 3.5)
                                        Capsule().fill(Color.white.opacity(0.8)).frame(width: 22, height: 2.5)
                                    }
                                }
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.primary.opacity(0.14))
                                .frame(width: 84, height: 5)
                                .padding(.bottom, 5)
                        }
                    }
                }
                .frame(height: 58)

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(style.title)
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(shortDescription)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(WhisperloomTheme.sheetFill(scheme, theme: theme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.accentColor : WhisperloomTheme.hairline(scheme),
                                lineWidth: isSelected ? 1.6 : 0.75
                            )
                    }
            }
        }
        .buttonStyle(.plain)
    }

    private var shortDescription: String {
        switch style {
        case .notchFusion: "Blooms from MacBook notch"
        case .caretCapsule: "Follows active text cursor"
        case .minimalBottom: "Centered above the Dock"
        }
    }
}

private struct ThemeSwatchCard: View {
    @Environment(\.colorScheme) private var scheme
    let appearance: AppearanceTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                swatchPreview
                    .frame(width: 34, height: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text(appearance.title)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(WhisperloomTheme.sheetFill(scheme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.accentColor : WhisperloomTheme.hairline(scheme),
                                lineWidth: isSelected ? 1.6 : 0.75
                            )
                    }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var swatchPreview: some View {
        switch appearance {
        case .system:
            HStack(spacing: 0) {
                Color(red: 0.96, green: 0.96, blue: 0.95)
                Color(red: 0.10, green: 0.11, blue: 0.12)
            }
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            }
        case .dark:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.10))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
                }
        case .archivalPaper:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(red: 0.961, green: 0.945, blue: 0.910))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.75)
                }
        }
    }

    private var subtitle: String {
        switch appearance {
        case .system: "Follows macOS"
        case .dark: "Deep graphite"
        case .archivalPaper: "Warm vellum"
        }
    }
}
