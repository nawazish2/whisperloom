import SwiftUI
import WhisperloomCore

struct SettingsWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    var onOpenOnboarding: (() -> Void)? = nil
    @State private var launchAtLogin = LaunchAtLoginManager.isEnabled
    @State private var newBlockedBundle = ""

    var body: some View {
        @Bindable var store = coordinator.store

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings")
                        .font(WhisperloomTheme.displayTitle(28))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    Text("Configure your local Neural Engine model, trigger shortcut, HUD surface, and memory budget.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }

                // 1. Speech Model
                sectionGroup("Speech Model") {
                    VStack(spacing: 0) {
                        ForEach(Array(EngineKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                            if idx > 0 {
                                Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5).padding(.leading, 44)
                            }
                            engineRow(kind: kind, selected: store.preferences.selectedEngine == kind)
                        }
                    }

                    if let progress = coordinator.installProgress {
                        Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(progress.statusText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                Spacer()
                                Text("\(Int(progress.fraction * 100))%")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                            }
                            ProgressView(value: progress.fraction)
                        }
                        .padding(16)
                    }

                    if let err = coordinator.installError {
                        Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5)
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(WhisperloomTheme.accent)
                            .padding(16)
                    }
                }

                // 2. Trigger & Indicator
                sectionGroup("Trigger & HUD") {
                    VStack(spacing: 0) {
                        settingRow("Dictation shortcut") {
                            Picker("", selection: $store.preferences.shortcut) {
                                ForEach(TriggerShortcut.allCases) { item in
                                    Text(item.displayName).tag(item)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 210)
                            .onChange(of: store.preferences.shortcut) {
                                coordinator.syncShortcutAndPermissions()
                            }
                        }

                        rowDivider

                        settingRow("Microphone") {
                            Picker("", selection: $store.preferences.selectedMicrophoneUID) {
                                Text("Automatic (\(AudioInputDeviceManager.systemDefaultInput()?.name ?? "System Default"))").tag("")
                                ForEach(coordinator.availableMicrophones) { mic in
                                    Text(mic.name).tag(mic.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 230)
                        }

                        rowDivider

                        settingRow("Appearance") {
                            Picker("", selection: $store.preferences.appearanceTheme) {
                                ForEach(AppearanceTheme.allCases) { item in
                                    Text(item.title).tag(item)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 210)
                        }

                        rowDivider

                        settingRow("Indicator style") {
                            Picker("", selection: $store.preferences.hudStyle) {
                                ForEach(HUDSurfaceStyle.allCases) { item in
                                    Text(item.title).tag(item)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 210)
                        }

                        rowDivider

                        toggleRow("Double-tap shortcut to lock hands-free", isOn: $store.preferences.doubleTapLock)
                            .onChange(of: store.preferences.doubleTapLock) {
                                coordinator.syncShortcutAndPermissions()
                            }

                        rowDivider

                        toggleRow("Synthesized start and finish sound cues", isOn: $store.preferences.enableAcousticFoley)

                        rowDivider

                        toggleRow("Mute system audio while dictating", isOn: $store.preferences.muteSystemAudioWhileDictating)

                        rowDivider

                        toggleRow("Direct zero-clipboard insertion in native apps", isOn: $store.preferences.preferDirectAXInsert)

                        rowDivider

                        toggleRow("Restore previous clipboard after pasting", isOn: $store.preferences.preserveClipboard)

                        rowDivider

                        toggleRow("Auto-send Return in terminals (Ghostty, Terminal, iTerm2, Warp)", isOn: $store.preferences.enableAutoSendReturn)

                        rowDivider

                        toggleRow("Detect active meetings (Zoom, Meet, Teams, FaceTime)", isOn: $store.preferences.enableMeetingDetection)
                            .onChange(of: store.preferences.enableMeetingDetection) {
                                coordinator.syncMeetingDetectionSetting()
                            }

                        rowDivider

                        toggleRow("Launch Whisperloom at login", isOn: $launchAtLogin)
                            .onChange(of: launchAtLogin) { _, enabled in
                                _ = LaunchAtLoginManager.setEnabled(enabled)
                            }
                    }
                }

                // 3. Intelligence & Memory
                sectionGroup("Intelligence & Memory") {
                    VStack(spacing: 0) {
                        toggleRow("Live progressive ANE pre-decoding (instant release)", isOn: $store.preferences.enableLiveProgressiveANE)

                        rowDivider

                        toggleRow("CTC acoustic phrase booster for custom vocabulary", isOn: $store.preferences.useAcousticPhraseBooster)

                        rowDivider

                        toggleRow("Whisper mode auto-gain (quiet rooms)", isOn: $store.preferences.enableWhisperAutoGain)

                        rowDivider

                        toggleRow("Clean up self-corrections locally", isOn: $store.preferences.enableGuardedAIRewrite)

                        rowDivider

                        toggleRow("Command Mode when text is selected", isOn: $store.preferences.enableCommandMode)

                        rowDivider

                        toggleRow("Learn from post-paste edits locally (opt-in)", isOn: $store.preferences.enableImplicitAXLearning)

                        rowDivider

                        settingRow("Memory policy") {
                            Picker("", selection: $store.preferences.memoryPolicy) {
                                ForEach(MemoryPolicy.allCases) { policy in
                                    Text(policy.title).tag(policy)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 210)
                        }

                        rowDivider

                        settingRow("Current memory footprint") {
                            HStack(spacing: 10) {
                                Text(String(format: "%.1f MB", coordinator.footprintMB))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                if coordinator.isANEWeightsLoaded {
                                    Button("Unload Now") {
                                        coordinator.evictModelsNow()
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                // 4. Privacy, Permissions & App Blocklist
                sectionGroup("Privacy & Permissions") {
                    VStack(spacing: 0) {
                        settingRow("Permissions & setup guide") {
                            HStack(spacing: 8) {
                                Text(coordinator.permissions.coreDictationReady ? "All core permissions active" : "Setup needed")
                                    .font(.system(size: 12))
                                    .foregroundStyle(coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : WhisperloomTheme.accent)
                                if let onOpenOnboarding {
                                    Button("Open Setup") {
                                        onOpenOnboarding()
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }

                        rowDivider

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Learning blocklist (secure password fields are always ignored)")
                                .font(.system(size: 12))
                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                            HStack(spacing: 8) {
                                TextField("Bundle ID (e.g. com.bank.app)", text: $newBlockedBundle)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12.5))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 8))

                                Button("Block") {
                                    let trimmed = newBlockedBundle.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty, !store.preferences.blockedBundleIDs.contains(trimmed) else { return }
                                    store.preferences.blockedBundleIDs.append(trimmed)
                                    newBlockedBundle = ""
                                }
                                .controlSize(.small)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(store.preferences.blockedBundleIDs, id: \.self) { id in
                                        HStack(spacing: 5) {
                                            Text(id)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                            Button {
                                                store.preferences.blockedBundleIDs.removeAll { $0 == id }
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 8.5, weight: .semibold))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(WhisperloomTheme.recessed(scheme), in: .capsule)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 42)
            .padding(.bottom, 36)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onAppear {
            coordinator.refreshMicrophones()
        }
    }

    private func sectionGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

            WhisperloomSurface(padding: 0, cornerRadius: 16) {
                VStack(spacing: 0) {
                    content()
                }
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(WhisperloomTheme.hairline(scheme))
            .frame(height: 0.5)
            .padding(.leading, 16)
    }

    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
            Spacer()
            control()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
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
                        .strokeBorder(selected ? WhisperloomTheme.accent : WhisperloomTheme.hairline(scheme), lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                    if selected {
                        Circle()
                            .fill(WhisperloomTheme.accent)
                            .frame(width: 8, height: 8)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                Text(kind.badge)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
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
                        Text("Installed")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(WhisperloomTheme.emerald)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else {
                    Text("Built-in")
                        .font(.system(size: 11.5))
                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                }
            } else {
                Button(isInstalling ? "Installing..." : "Download") {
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
