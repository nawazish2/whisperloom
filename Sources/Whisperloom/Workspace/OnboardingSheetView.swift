import SwiftUI
import WhisperloomCore

/// Focused 3-step interactive onboarding flow (Spec Section 3 & 8).
/// 1. Live-detected permissions (Microphone, Accessibility, Input Monitoring)
/// 2. Personalization (Contacts name seeding + Parakeet v3 model)
/// 3. Live "Try It Now" test field so the first dictation succeeds before finishing.
struct OnboardingSheetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    let coordinator: WhisperloomSessionCoordinator

    @State private var step: Int = 0
    @FocusState private var testFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Step indicator dots (8-pt rhythm)
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { idx in
                    Capsule(style: .continuous)
                        .fill(idx == step ? WhisperloomTheme.accent : WhisperloomTheme.hairline(scheme))
                        .frame(width: idx == step ? 24 : 8, height: 6)
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 16)

            Group {
                switch step {
                case 0: permissionsStep
                case 1: personalizeStep
                default: tryItNowStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 32)

            Rectangle()
                .fill(WhisperloomTheme.hairline(scheme))
                .frame(height: 0.5)

            HStack {
                if step > 0 {
                    Button("Back") {
                        withAnimation(WhisperloomTheme.springFast) { step -= 1 }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                } else {
                    Button("Skip for now") {
                        coordinator.store.preferences.hasCompletedOnboarding = true
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                }

                Spacer()

                if step < 2 {
                    WhisperloomPrimaryButton("Continue", icon: "arrow.right") {
                        withAnimation(WhisperloomTheme.springFast) { step += 1 }
                    }
                } else {
                    WhisperloomPrimaryButton("Start Using Whisperloom", icon: "checkmark") {
                        coordinator.store.preferences.hasCompletedOnboarding = true
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 560, height: 470)
        .background(WhisperloomTheme.canvas(scheme))
        .onAppear {
            coordinator.syncShortcutAndPermissions()
        }
        .onChange(of: testFieldFocused) { _, focused in
            coordinator.isSandboxFocused = focused
        }
    }

    // MARK: - Step 1: Permissions (Live Detection)

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Private by architecture.")
                    .font(WhisperloomTheme.displayTitle(26))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                Text("Everything runs on your Mac's Apple Neural Engine. Grant these permissions once so Whisperloom can listen and paste into any app.")
                    .font(.system(size: 13))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            }

            VStack(spacing: 10) {
                permissionRow(
                    title: "Microphone",
                    reason: "Captures 16 kHz voice strictly while holding your shortcut.",
                    granted: coordinator.permissions.microphoneGranted,
                    actionLabel: "Allow"
                ) {
                    Task { _ = await coordinator.permissions.requestMicrophone() }
                }

                permissionRow(
                    title: "Accessibility",
                    reason: "Pastes cleanly into your cursor without stealing focus and learns from corrections.",
                    granted: coordinator.permissions.accessibilityGranted,
                    actionLabel: "Open Settings"
                ) {
                    coordinator.permissions.promptAccessibility()
                }

                permissionRow(
                    title: "Input Monitoring",
                    reason: "Detects your global hold-to-talk shortcut reliably across full-screen Spaces.",
                    granted: coordinator.permissions.inputMonitoringGranted,
                    actionLabel: "Allow"
                ) {
                    coordinator.permissions.requestInputMonitoring()
                }
            }
        }
    }

    private func permissionRow(
        title: String,
        reason: String,
        granted: Bool,
        actionLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        WhisperloomSurface(padding: 14, cornerRadius: 12) {
            HStack(spacing: 12) {
                Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(granted ? WhisperloomTheme.emerald : WhisperloomTheme.tertiaryInk(scheme))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    Text(reason)
                        .font(.system(size: 11.5))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }

                Spacer()

                if granted {
                    Text("Granted")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(WhisperloomTheme.emerald)
                } else {
                    Button(actionLabel, action: action)
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Step 2: Personalize (Contacts + Model)

    private var personalizeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Make it yours.")
                    .font(WhisperloomTheme.displayTitle(26))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                Text("Whisperloom improves every week by learning your vocabulary and colleagues' names locally.")
                    .font(.system(size: 13))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            }

            WhisperloomSurface(padding: 16, cornerRadius: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Import names from Contacts")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(coordinator.contactsImportStatus ?? "Optional. Reads names locally so coworkers and friends spell accurately from day one.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }
                    Spacer()
                    Button("Import") {
                        coordinator.importContactsIntoVocabulary()
                    }
                    .controlSize(.small)
                }
            }

            WhisperloomSurface(padding: 16, cornerRadius: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Parakeet TDT v3 (Apple Neural Engine)")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(coordinator.isEngineInstalled(.parakeetV3ANE)
                             ? "Installed and ready on Apple Neural Engine (0% GPU)."
                             : "Optional 460 MB Core ML model (~65 ms latency, 25 languages). Built-in Apple Speech works immediately while it installs.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }
                    Spacer()
                    if coordinator.isEngineInstalled(.parakeetV3ANE) {
                        Text("Ready")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(WhisperloomTheme.emerald)
                    } else {
                        Button(coordinator.installProgress != nil ? "Installing..." : "Install") {
                            coordinator.downloadAndActivate(.parakeetV3ANE)
                        }
                        .controlSize(.small)
                        .disabled(coordinator.installProgress != nil)
                    }
                }
            }
        }
    }

    // MARK: - Step 3: Live Try-It-Now Sandbox

    private var tryItNowStep: some View {
        @Bindable var bindableCoordinator = coordinator

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Try your first dictation.")
                    .font(WhisperloomTheme.displayTitle(26))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                Text("Click below, hold \(coordinator.store.preferences.shortcut.pillGlyph), say a sentence, and release.")
                    .font(.system(size: 13))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            }

            WhisperloomSurface(padding: 16, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $bindableCoordinator.sandboxText)
                            .font(.system(size: 14))
                            .scrollContentBackground(.hidden)
                            .focused($testFieldFocused)
                            .frame(height: 110)

                        if coordinator.sandboxText.isEmpty {
                            Text("Hold \(coordinator.store.preferences.shortcut.pillGlyph) and say: \"Hey Whisperloom, let's ship this on Thursday.\"")
                                .font(.system(size: 13.5))
                                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                .padding(.top, 2)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                    }

                    if coordinator.phase.isRecordingOrBusy {
                        CALayerWaveformView(
                            bands: coordinator.spectrumBands,
                            barCount: 24,
                            barWidth: 2.2,
                            barSpacing: 2.0,
                            color: .controlAccentColor
                        )
                        .frame(height: 20)
                    }
                }
            }
        }
    }
}
