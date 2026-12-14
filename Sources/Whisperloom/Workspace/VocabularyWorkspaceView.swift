import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WhisperloomCore

struct VocabularyWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    @State private var selectedCategory: VocabularyCategory?
    @State private var newSpoken = ""
    @State private var newReplacement = ""
    @State private var newCategory: VocabularyCategory = .jargon

    private var visibleEntries: [VocabularyEntry] {
        guard let selectedCategory else { return coordinator.store.vocabulary }
        return coordinator.store.vocabulary.filter { $0.category == selectedCategory }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Vocabulary")
                            .font(WhisperloomTheme.displayTitle(28))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        Text("SQLite-backed lexicon ranked by recency and app context. Boosts Parakeet decoder logits and phonetic matching.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button("Import Contacts") {
                            coordinator.importContactsIntoVocabulary()
                        }
                        .controlSize(.small)

                        Button("Export JSON") {
                            exportDictionaryJSON()
                        }
                        .controlSize(.small)

                        Button("Import JSON") {
                            importDictionaryJSON()
                        }
                        .controlSize(.small)
                    }
                }

                if let status = coordinator.contactsImportStatus {
                    Text(status)
                        .font(.system(size: 12))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                }

                // Learning health metric + pending implicit AX suggestions
                if !coordinator.pendingSuggestions.isEmpty || coordinator.learningAnalytics.totalWordsDictated > 0 {
                    WhisperloomSurface(padding: 14, cornerRadius: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Personalization")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Spacer()
                                Text(String(
                                    format: "%.1f corrections / 100 words · %d learned",
                                    coordinator.learningAnalytics.correctionsPer100Words,
                                    coordinator.learningAnalytics.promotedTermCount
                                ))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                            }

                            if !coordinator.pendingSuggestions.isEmpty {
                                ForEach(coordinator.pendingSuggestions.prefix(4)) { suggestion in
                                    HStack(spacing: 10) {
                                        Text("Suggested:")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                        Text("\"\(suggestion.heard)\" → \"\(suggestion.intended)\"")
                                            .font(.system(size: 12.5, weight: .medium))
                                        Spacer()
                                        Button("Approve") {
                                            coordinator.approveSuggestion(suggestion)
                                        }
                                        .controlSize(.mini)
                                        .buttonStyle(.borderedProminent)

                                        Button("Dismiss") {
                                            coordinator.dismissSuggestion(suggestion)
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                            }
                        }
                    }
                }

                // Inline Pill Creator
                WhisperloomSurface(padding: 12, cornerRadius: 14) {
                    HStack(spacing: 10) {
                        TextField("Heard as", text: $newSpoken)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 8))

                        Image(systemName: "arrow.right")
                            .font(.system(size: 11))
                            .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))

                        TextField("Replace with", text: $newReplacement)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 8))

                        Picker("", selection: $newCategory) {
                            ForEach(VocabularyCategory.allCases) { cat in
                                Text(cat.label).tag(cat)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 126)

                        WhisperloomPrimaryButton("Add") {
                            addItem()
                        }
                        .disabled(
                            newSpoken.trimmingCharacters(in: .whitespaces).isEmpty ||
                            newReplacement.trimmingCharacters(in: .whitespaces).isEmpty
                        )
                    }
                }

                // Category Filter Pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        filterChip("All", active: selectedCategory == nil) { selectedCategory = nil }
                        ForEach(VocabularyCategory.allCases) { cat in
                            filterChip(cat.label, active: selectedCategory == cat) { selectedCategory = cat }
                        }
                    }
                }

                // Lexicon Table
                WhisperloomSurface(padding: 0, cornerRadius: 16) {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 {
                                Rectangle()
                                    .fill(WhisperloomTheme.hairline(scheme))
                                    .frame(height: 0.5)
                                    .padding(.leading, 18)
                            }
                            HStack(spacing: 12) {
                                Text(entry.spoken)
                                    .font(.system(size: 13))
                                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                    .frame(minWidth: 130, alignment: .leading)

                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10))
                                    .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))

                                Text(entry.replacement)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                                Spacer()

                                Text(entry.category.label)
                                    .font(.system(size: 11))
                                    .foregroundStyle(entry.category == .learned ? WhisperloomTheme.accent : WhisperloomTheme.tertiaryInk(scheme))

                                Button {
                                    coordinator.store.vocabulary.removeAll { $0.id == entry.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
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

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? WhisperloomTheme.primaryInk(scheme) : WhisperloomTheme.secondaryInk(scheme))
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background {
                    Capsule(style: .continuous)
                        .fill(active ? WhisperloomTheme.cardTop(scheme) : Color.clear)
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(active ? WhisperloomTheme.hairline(scheme) : Color.clear, lineWidth: 0.6)
                        }
                }
        }
        .buttonStyle(.plain)
    }

    private func addItem() {
        let s = newSpoken.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = newReplacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !r.isEmpty else { return }
        coordinator.addDictionaryTerm(heard: s, intended: r, category: newCategory)
        newSpoken = ""
        newReplacement = ""
    }

    private func exportDictionaryJSON() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "whisperloom-vocabulary.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(coordinator.store.vocabulary) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func importDictionaryJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let imported = try? JSONDecoder().decode([VocabularyEntry].self, from: data) else { return }
        for item in imported {
            coordinator.addDictionaryTerm(heard: item.spoken, intended: item.replacement, category: item.category)
        }
    }
}
