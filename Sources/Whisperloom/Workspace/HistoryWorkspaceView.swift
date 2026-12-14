import AppKit
import SwiftUI
import WhisperloomCore

struct HistoryWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @State private var searchQuery = ""
    @State private var editingRecordID: UUID?
    @State private var draftCorrection = ""

    private var filteredRecords: [HistoryRecord] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return coordinator.store.history }
        return coordinator.store.history.filter { rec in
            rec.finalText.lowercased().contains(query) ||
            rec.appName.lowercased().contains(query) ||
            rec.styleName.lowercased().contains(query)
        }
    }

    var body: some View {
        @Bindable var store = coordinator.store

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("History")
                            .font(WhisperloomTheme.displayTitle(28))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        Text("Edit any transcript once to teach Whisperloom your spelling automatically.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }

                    Spacer()

                    HStack(spacing: 12) {
                        Toggle("Save history", isOn: $store.preferences.keepHistory)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 12))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                        if !store.history.isEmpty {
                            Button("Clear") {
                                for item in store.history {
                                    if let f = item.vaultAudioFile {
                                        Task { await AudioVault.shared.delete(filename: f) }
                                    }
                                }
                                store.history.removeAll()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        }
                    }
                }

                // Pill Search Bar
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                    TextField("Search transcripts or apps...", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9.5)
                .background {
                    Capsule(style: .continuous)
                        .fill(WhisperloomTheme.recessed(scheme))
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.6)
                        }
                }

                if filteredRecords.isEmpty {
                    WhisperloomSurface(padding: 32, cornerRadius: 16) {
                        VStack(spacing: 12) {
                            AcousticRingsEmblem(icon: "clock")
                            Text(store.preferences.keepHistory ? "No dictations recorded yet." : "History saving is turned off.")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                            Text("Hold \(store.preferences.shortcut.pillGlyph) anywhere to speak. Everything stays on your Mac.")
                                .font(.system(size: 12))
                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    WhisperloomSurface(padding: 0, cornerRadius: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(filteredRecords.enumerated()), id: \.element.id) { idx, record in
                                if idx > 0 {
                                    Rectangle()
                                        .fill(WhisperloomTheme.hairline(scheme))
                                        .frame(height: 0.5)
                                        .padding(.leading, 18)
                                }
                                recordRow(record)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 42)
            .padding(.bottom, 36)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func recordRow(_ record: HistoryRecord) -> some View {
        let isEditing = editingRecordID == record.id

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Text(record.appName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                Text("·")
                    .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11.5))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                if record.wasCommandMode {
                    Text("Command")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WhisperloomTheme.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(WhisperloomTheme.accentSoft, in: .capsule)
                }

                Spacer()

                HStack(spacing: 6) {
                    if record.wordsPerMinute > 0 {
                        Text("\(record.wordsPerMinute) WPM")
                    }
                    if record.asrLatencyMs > 0 {
                        if record.wordsPerMinute > 0 { Text("·") }
                        Text("\(record.asrLatencyMs) ms")
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
            }

            if case .failed(let reason) = record.status {
                Text("Interrupted: \(reason)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(WhisperloomTheme.accent)
            } else if isEditing {
                HStack(spacing: 8) {
                    TextField("Edit to teach vocabulary...", text: $draftCorrection)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 8))

                    WhisperloomPrimaryButton("Save") {
                        coordinator.submitHistoryEdit(record: record, editedText: draftCorrection)
                        editingRecordID = nil
                    }

                    Button("Cancel") {
                        editingRecordID = nil
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }
            } else {
                Text(record.finalText)
                    .font(.system(size: 14))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }

            HStack(spacing: 16) {
                if !record.finalText.isEmpty {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(record.finalText, forType: .string)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                    Button("Edit & Learn") {
                        draftCorrection = record.finalText
                        editingRecordID = record.id
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }

                if record.vaultAudioFile != nil {
                    Button("Retry") {
                        coordinator.retryHistoryRecord(record)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }

                Spacer()

                Button {
                    if let f = record.vaultAudioFile {
                        Task { await AudioVault.shared.delete(filename: f) }
                    }
                    coordinator.store.history.removeAll { $0.id == record.id }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}
