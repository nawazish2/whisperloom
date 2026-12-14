import AppKit
import SwiftUI
import WhisperloomCore

struct StylesWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    var body: some View {
        @Bindable var store = coordinator.store

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Styles")
                            .font(WhisperloomTheme.displayTitle(28))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        Text("Automatically adapts tone, punctuation, and code symbols to the app you are typing into.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }

                    Spacer()

                    Button("Reset defaults") {
                        store.styles = WritingStyleProfile.defaults
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }

                ForEach($store.styles) { $profile in
                    styleCard($profile)
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 42)
            .padding(.bottom, 36)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func styleCard(_ profile: Binding<WritingStyleProfile>) -> some View {
        WhisperloomSurface(padding: 18, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.wrappedValue.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        Text(profile.wrappedValue.subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }

                    Spacer()

                    Menu("Assign App") {
                        ForEach(runningApps(), id: \.bundleID) { app in
                            Button(app.name) {
                                assignApp(bundleID: app.bundleID, to: profile.wrappedValue.id)
                            }
                        }
                    }
                    .controlSize(.small)
                    .fixedSize()
                }

                TextField("Formatting guidance...", text: profile.instructions, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    .padding(11)
                    .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 10))

                HStack(spacing: 20) {
                    Toggle("Harvest code symbols", isOn: profile.preserveTechnicalIdentifiers)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                    Toggle("Clean self-corrections", isOn: profile.removeFillersAndSelfCorrections)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                    Toggle("Format lists", isOn: profile.formatSpokenLists)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                }
                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                if !profile.wrappedValue.matchedBundleIDs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(profile.wrappedValue.matchedBundleIDs, id: \.self) { id in
                                HStack(spacing: 5) {
                                    Text(id.split(separator: ".").last.map(String.init) ?? id)
                                        .font(.system(size: 11))
                                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                    Button {
                                        profile.wrappedValue.matchedBundleIDs.removeAll { $0 == id }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(WhisperloomTheme.recessed(scheme), in: .capsule)
                            }
                        }
                    }
                }
            }
        }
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
