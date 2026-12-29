import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WhisperloomCore

struct VocabularyWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    @State private var selectedCategory: VocabularyCategory?
    @State private var searchQuery = ""
    @State private var newSpoken = ""
    @State private var newReplacement = ""
    @State private var newCategory: VocabularyCategory = .jargon

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    private var visibleEntries: [VocabularyEntry] {
        let base: [VocabularyEntry] = if let selectedCategory {
            coordinator.store.vocabulary.filter { $0.category == selectedCategory }
        } else {
            coordinator.store.vocabulary
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.spoken.lowercased().contains(q) || $0.replacement.lowercased().contains(q)
        }
    }

    var body: some View {
        WorkspacePageContainer(spacing: 20) {
            WorkspacePageHeader(
                "Vocabulary",
                subtitle: "Personal SQLite dictionary ranked by recency and app context. Biases Neural Engine decoding and phonetic rescue."
            ) {
                HStack(spacing: 8) {
                    Button("Seed Contacts") {
                        coordinator.importContactsIntoVocabulary()
                    }
                    .controlSize(.small)

                    Menu {
                        Button("Import JSON...") { importDictionaryJSON() }
                        Button("Export JSON...") { exportDictionaryJSON() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
            }

            if let status = coordinator.contactsImportStatus {
                Text(status)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            // 1. Personalization Learning Loop Card (when suggestions or metrics exist)
            if !coordinator.pendingSuggestions.isEmpty || coordinator.learningAnalytics.totalWordsDictated > 0 {
                WhisperloomSurface(padding: 16, cornerRadius: 15, theme: theme) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Label("Adaptive learning", systemImage: "sparkles")
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            Text(String(
                                format: "%.1f fixes / 100w · %d terms learned",
                                coordinator.learningAnalytics.correctionsPer100Words,
                                coordinator.learningAnalytics.promotedTermCount
                            ))
                            .font(WhisperloomTheme.telemetry(11.5))
                            .foregroundStyle(.secondary)
                        }

                        if !coordinator.pendingSuggestions.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(coordinator.pendingSuggestions.prefix(4)) { suggestion in
                                    HStack(spacing: 10) {
                                        Text(suggestion.heard)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(.secondary)
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                        Text(suggestion.intended)
                                            .font(.system(size: 13, weight: .semibold))
                                        Spacer()
                                        Button("Learn") {
                                            coordinator.approveSuggestion(suggestion)
                                        }
                                        .controlSize(.small)
                                        .buttonStyle(.borderedProminent)

                                        Button("Ignore") {
                                            coordinator.dismissSuggestion(suggestion)
                                        }
                                        .controlSize(.small)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .rect(cornerRadius: 9, style: .continuous))
                                }
                            }
                        }
                    }
                }
            }

            // 2. Quick Add Composer
            WhisperloomSurface(padding: 14, cornerRadius: 15, theme: theme) {
                HStack(spacing: 10) {
                    TextField("When heard as (e.g. cube control)", text: $newSpoken)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .rect(cornerRadius: 9, style: .continuous))

                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)

                    TextField("Write as (e.g. kubectl)", text: $newReplacement)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(WhisperloomTheme.recessed(scheme, theme: theme), in: .rect(cornerRadius: 9, style: .continuous))
                        .onSubmit { addItem() }

                    Picker("", selection: $newCategory) {
                        ForEach(VocabularyCategory.allCases) { cat in
                            Text(cat.label).tag(cat)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)

                    WhisperloomPrimaryButton("Add Term", icon: "plus") {
                        addItem()
                    }
                    .disabled(
                        newSpoken.trimmingCharacters(in: .whitespaces).isEmpty ||
                        newReplacement.trimmingCharacters(in: .whitespaces).isEmpty
                    )
                }
            }

            // 3. Search + Category Filter Bar
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField("Search \(coordinator.store.vocabulary.count) terms...", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6.5)
                .frame(width: 210)
                .background {
                    Capsule(style: .continuous)
                        .fill(WhisperloomTheme.sheetFill(scheme, theme: theme))
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.75)
                        }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip("All", count: coordinator.store.vocabulary.count, active: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(VocabularyCategory.allCases) { cat in
                            let count = coordinator.store.vocabulary.filter { $0.category == cat }.count
                            filterChip(cat.label, count: count, active: selectedCategory == cat) {
                                selectedCategory = cat
                            }
                        }
                    }
                }
            }

            // 4. Dictionary Ledger
            if visibleEntries.isEmpty {
                WhisperloomSurface(padding: 32, cornerRadius: 15, theme: theme) {
                    VStack(spacing: 8) {
                        AcousticRingsEmblem(icon: "textformat.abc")
                        Text("No terms match this filter")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Add technical jargon, product names, or say \"Add Mongoose to my dictionary\" while dictating.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                WhisperloomSurface(padding: 0, cornerRadius: 15, theme: theme) {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 {
                                Rectangle()
                                    .fill(WhisperloomTheme.hairline(scheme))
                                    .frame(height: 0.75)
                                    .padding(.leading, 18)
                            }
                            HStack(spacing: 12) {
                                Text(entry.spoken)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 170, alignment: .leading)
                                    .lineLimit(1)

                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)

                                Text(entry.replacement)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.primary)

                                Spacer()

                                if entry.useCount > 1 {
                                    Text("\(entry.useCount)×")
                                        .font(WhisperloomTheme.telemetry(10.5))
                                        .foregroundStyle(.tertiary)
                                }

                                Text(entry.category.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(entry.category == .learned ? Color.accentColor : .secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        entry.category == .learned ? WhisperloomTheme.accentSoft : WhisperloomTheme.recessed(scheme, theme: theme),
                                        in: .capsule
                                    )

                                Button {
                                    coordinator.store.vocabulary.removeAll { $0.id == entry.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                                .help("Remove term")
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11.5)
                        }
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, design: .rounded).monospacedDigit())
                        .foregroundStyle(active ? .secondary : .tertiary)
                }
            }
            .foregroundStyle(active ? .primary : .secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background {
                Capsule(style: .continuous)
                    .fill(active ? WhisperloomTheme.sheetFill(scheme, theme: theme) : Color.clear)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(active ? WhisperloomTheme.hairline(scheme) : Color.clear, lineWidth: 0.75)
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
