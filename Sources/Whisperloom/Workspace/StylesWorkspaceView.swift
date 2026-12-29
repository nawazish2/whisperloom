import AppKit
import SwiftUI
import WhisperloomCore

struct StylesWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    var body: some View {
        @Bindable var store = coordinator.store

        WorkspacePageContainer(spacing: 20) {
            WorkspacePageHeader(
                "Styles",
                subtitle: "Context-aware formatting per app. Whisperloom switches tone, punctuation, and code-symbol harvesting automatically."
            ) {
                Button("Reset Defaults") {
                    store.styles = WritingStyleProfile.defaults
                }
                .controlSize(.small)
            }

            ForEach($store.styles) { $profile in
                styleCard($profile)
            }
        }
    }

    private func styleCard(_ profile: Binding<WritingStyleProfile>) -> some View {
        let val = profile.wrappedValue
        let sample = sampleTransformation(for: val.tone)

        return WhisperloomSurface(padding: 20, cornerRadius: 15, theme: theme) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    SettingSymbolBadge(iconForTone(val.tone))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(val.name)
                            .font(.system(size: 15, weight: .semibold))
                        Text(val.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Menu {
                        ForEach(runningApps(), id: \.bundleID) { app in
                            Button(app.name) {
                                assignApp(bundleID: app.bundleID, to: val.id)
                            }
                        }
                    } label: {
                        Label("Assign App", systemImage: "plus")
                    }
                    .controlSize(.small)
                    .fixedSize()
                }

                // Live Spoken -> Written Transformation Preview
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Spoken")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.tertiary)
                        Text(sample.spoken)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "arrow.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 16)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Inserted")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                        Text(sample.inserted)
                            .font(val.tone == .codeAndTerminal ? .system(size: 12, design: .monospaced) : .system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .rect(cornerRadius: 10, style: .continuous))

                TextField("Custom formatting instructions...", text: profile.instructions, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(WhisperloomTheme.recessed(scheme, theme: theme).opacity(0.65), in: .rect(cornerRadius: 9, style: .continuous))

                HStack(spacing: 18) {
                    Toggle("Harvest editor symbols", isOn: profile.preserveTechnicalIdentifiers)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                    Toggle("Resolve self-repairs", isOn: profile.removeFillersAndSelfCorrections)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                    Toggle("Structure spoken lists", isOn: profile.formatSpokenLists)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                }
                .foregroundStyle(.secondary)

                if !val.matchedBundleIDs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(val.matchedBundleIDs, id: \.self) { id in
                                HStack(spacing: 6) {
                                    AppIconBadge(bundleID: id, fallbackSymbol: "app", size: 15)
                                    Text(displayName(forBundleID: id))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Button {
                                        profile.wrappedValue.matchedBundleIDs.removeAll { $0 == id }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .capsule)
                            }
                        }
                    }
                }
            }
        }
    }

    private func iconForTone(_ tone: StyleTone) -> String {
        switch tone {
        case .codeAndTerminal: "chevron.left.forwardslash.chevron.right"
        case .personalChat: "bubble.left.and.bubble.right"
        case .workEmail: "envelope"
        case .cleanNotes: "doc.text"
        }
    }

    private func sampleTransformation(for tone: StyleTone) -> (spoken: String, inserted: String) {
        switch tone {
        case .codeAndTerminal:
            (
                "\"update bark spectrum analyzer and push to github dot com\"",
                "Update BarkSpectrumAnalyzer and push to github.com."
            )
        case .personalChat:
            (
                "\"hey um shipping at 4 sorry no at 5 today\"",
                "Hey, shipping at 5 today"
            )
        case .workEmail:
            (
                "\"send report to dev at whisperloom dot app latency dropped eighty five percent\"",
                "Send report to dev@whisperloom.app. Latency dropped 85%."
            )
        case .cleanNotes:
            (
                "\"two lakh downloads new line scratch that three lakh downloads\"",
                "3,00,000 downloads"
            )
        }
    }

    private func displayName(forBundleID bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }

    private func assignApp(bundleID: String, to profileID: UUID) {
        for idx in coordinator.store.styles.indices {
            coordinator.store.styles[idx].matchedBundleIDs.removeAll { $0 == bundleID }
            if coordinator.store.styles[idx].id == profileID {
                coordinator.store.styles[idx].matchedBundleIDs.append(bundleID)
            }
        }
    }

    private func runningApps() -> [(name: String, bundleID: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app in
                guard let id = app.bundleIdentifier else { return nil }
                return (name: app.localizedName ?? id, bundleID: id)
            }
            .sorted { $0.name < $1.name }
    }
}
