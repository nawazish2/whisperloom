import AppKit
import SwiftUI
import WhisperloomCore

struct HistoryWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @State private var searchQuery = ""
    @State private var editingRecordID: UUID?
    @State private var draftCorrection = ""
    @State private var copiedID: UUID?

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    private struct DayGroup: Identifiable {
        let id: Date
        let title: String
        let records: [HistoryRecord]
    }

    private var filteredRecords: [HistoryRecord] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return coordinator.store.history }
        return coordinator.store.history.filter { rec in
            rec.finalText.lowercased().contains(query) ||
            rec.appName.lowercased().contains(query) ||
            rec.styleName.lowercased().contains(query)
        }
    }

    private var dayGroups: [DayGroup] {
        let cal = Calendar.current
        var buckets: [Date: [HistoryRecord]] = [:]
        for rec in filteredRecords {
            let day = cal.startOfDay(for: rec.timestamp)
            buckets[day, default: []].append(rec)
        }
        return buckets.keys.sorted(by: >).map { day in
            let label: String
            if cal.isDateInToday(day) {
                label = "Today"
            } else if cal.isDateInYesterday(day) {
                label = "Yesterday"
            } else {
                label = day.formatted(date: .abbreviated, time: .omitted)
            }
            return DayGroup(id: day, title: label, records: buckets[day] ?? [])
        }
    }

    var body: some View {
        @Bindable var store = coordinator.store

        WorkspacePageContainer(spacing: 20) {
            WorkspacePageHeader(
                "History",
                subtitle: "Replay local voice clips, copy past dictations, or edit any word once to teach your spelling."
            ) {
                HStack(spacing: 12) {
                    Toggle("Save history", isOn: $store.preferences.keepHistory)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    if !store.history.isEmpty {
                        Button("Clear All") {
                            VaultAudioPlayer.shared.stop()
                            for item in store.history {
                                if let f = item.vaultAudioFile {
                                    Task { await AudioVault.shared.delete(filename: f) }
                                }
                            }
                            store.history.removeAll()
                        }
                        .controlSize(.small)
                    }
                }
            }

            // Search Bar
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Filter by spoken words, app, or style...", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(WhisperloomTheme.sheetFill(scheme, theme: theme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.75)
                    }
            }

            if dayGroups.isEmpty {
                WhisperloomSurface(padding: 36, cornerRadius: 15, theme: theme) {
                    VStack(spacing: 10) {
                        AcousticRingsEmblem(icon: "clock")
                        Text(store.preferences.keepHistory
                             ? (searchQuery.isEmpty ? "No dictations recorded yet" : "No matching transcripts")
                             : "History saving is turned off")
                            .font(.system(size: 14.5, weight: .semibold))
                        Text(searchQuery.isEmpty
                             ? "Hold \(store.preferences.shortcut.pillGlyph) in any app to speak. Transcripts and compressed audio stay strictly on your Mac."
                             : "Try a different keyword or clear the search filter.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                ForEach(dayGroups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(group.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(group.records.count) \(group.records.count == 1 ? "entry" : "entries")")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 4)

                        WhisperloomSurface(padding: 0, cornerRadius: 15, theme: theme) {
                            VStack(spacing: 0) {
                                ForEach(Array(group.records.enumerated()), id: \.element.id) { idx, record in
                                    if idx > 0 {
                                        Rectangle()
                                            .fill(WhisperloomTheme.hairline(scheme))
                                            .frame(height: 0.75)
                                            .padding(.leading, 52)
                                    }
                                    recordRow(record)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func recordRow(_ record: HistoryRecord) -> some View {
        let isEditing = editingRecordID == record.id
        let isCopied = copiedID == record.id
        let isPlaying = record.vaultAudioFile != nil && VaultAudioPlayer.shared.playingFilename == record.vaultAudioFile

        return HStack(alignment: .top, spacing: 13) {
            AppIconBadge(bundleID: record.appBundleID, size: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(record.appName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(record.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    if record.wasCommandMode {
                        Text("Command")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(WhisperloomTheme.accentSoft, in: .capsule)
                    }

                    Spacer()

                    HStack(spacing: 10) {
                        if record.wordsPerMinute > 0 {
                            Text("\(record.wordsPerMinute) wpm")
                        }
                        if record.asrLatencyMs > 0 {
                            Text("\(record.asrLatencyMs) ms")
                        }
                    }
                    .font(WhisperloomTheme.telemetry(11))
                    .foregroundStyle(.tertiary)
                }

                if case .failed(let reason) = record.status {
                    Text("Interrupted: \(reason)")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                } else if isEditing {
                    HStack(spacing: 8) {
                        TextField("Correct a word to teach Whisperloom...", text: $draftCorrection)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .rect(cornerRadius: 8, style: .continuous))
                            .onSubmit {
                                coordinator.submitHistoryEdit(record: record, editedText: draftCorrection)
                                editingRecordID = nil
                            }

                        WhisperloomPrimaryButton("Save & Learn") {
                            coordinator.submitHistoryEdit(record: record, editedText: draftCorrection)
                            editingRecordID = nil
                        }

                        Button("Cancel") {
                            editingRecordID = nil
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    }
                } else {
                    Text(record.finalText)
                        .font(.system(size: 14))
                        .lineSpacing(3.5)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }

                HStack(spacing: 14) {
                    if let audioFile = record.vaultAudioFile {
                        actionLink(
                            isPlaying ? "Stop" : "Play clip",
                            icon: isPlaying ? "stop.fill" : "play.fill",
                            highlighted: isPlaying
                        ) {
                            VaultAudioPlayer.shared.toggle(filename: audioFile)
                        }
                    }

                    if !record.finalText.isEmpty {
                        actionLink(
                            isCopied ? "Copied" : "Copy",
                            icon: isCopied ? "checkmark" : "doc.on.doc",
                            highlighted: isCopied
                        ) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(record.finalText, forType: .string)
                            copiedID = record.id
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.4))
                                if copiedID == record.id { copiedID = nil }
                            }
                        }

                        actionLink("Teach spelling", icon: "character.textbox") {
                            draftCorrection = record.finalText
                            editingRecordID = record.id
                        }
                    }

                    if record.vaultAudioFile != nil {
                        actionLink("Re-run ANE", icon: "arrow.clockwise") {
                            coordinator.retryHistoryRecord(record)
                        }
                    }

                    Spacer()

                    Button {
                        if let f = record.vaultAudioFile {
                            if VaultAudioPlayer.shared.playingFilename == f {
                                VaultAudioPlayer.shared.stop()
                            }
                            Task { await AudioVault.shared.delete(filename: f) }
                        }
                        coordinator.store.history.removeAll { $0.id == record.id }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Delete entry")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func actionLink(
        _ title: String,
        icon: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(highlighted ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
    }
}
