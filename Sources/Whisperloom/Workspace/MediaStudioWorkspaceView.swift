import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WhisperloomCore

struct MediaStudioWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    @State private var isDropTargeted = false
    @State private var selectedResultID: UUID?

    private var activeResult: TranscribedMediaResult? {
        if let id = selectedResultID,
           let match = coordinator.mediaStudio.results.first(where: { $0.id == id }) {
            return match
        }
        return coordinator.mediaStudio.results.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Transcribe")
                            .font(WhisperloomTheme.displayTitle(28))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        Text("Drop any audio or video file. Streams directly from disk on the Apple Neural Engine in ~1.2 MB constant RAM.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }

                    Spacer()

                    WhisperloomPrimaryButton("Choose File", icon: "plus") {
                        openFilePicker()
                    }
                    .disabled(coordinator.mediaStudio.isTranscribing)
                }

                // Editorial Drag-and-Drop Zone
                dropZoneCard

                if let err = coordinator.mediaStudio.errorMessage {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(WhisperloomTheme.accent)
                }

                if let result = activeResult {
                    resultDisplayCard(result)
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 42)
            .padding(.bottom, 36)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
    }

    private var dropZoneCard: some View {
        WhisperloomSurface(padding: 28, cornerRadius: 16) {
            VStack(spacing: 14) {
                if coordinator.mediaStudio.isTranscribing {
                    ProgressView(value: coordinator.mediaStudio.progress)
                        .frame(maxWidth: 320)

                    Text("Transcribing \(coordinator.mediaStudio.activeFileName)...")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                    Text("\(Int(coordinator.mediaStudio.progress * 100))% · Disk-backed Apple Neural Engine")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                } else {
                    AcousticRingsEmblem(icon: "waveform.badge.plus")

                    VStack(spacing: 4) {
                        Text(isDropTargeted ? "Release to transcribe locally" : "Drop audio or video files here")
                            .font(WhisperloomTheme.displayTitle(21))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                        Text("MP3 · M4A · WAV · AAC · FLAC · MP4 · MOV · Voice Memos")
                            .font(.system(size: 11.5))
                            .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(WhisperloomTheme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .animation(WhisperloomTheme.springFast, value: isDropTargeted)
    }

    private func resultDisplayCard(_ result: TranscribedMediaResult) -> some View {
        WhisperloomSurface(padding: 20, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(result.fileName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                        HStack(spacing: 7) {
                            Text(TranscribedMediaResult.formatShortTime(result.durationSeconds))
                            Text("·")
                            Text(String(format: "Done in %.1fs", result.processingSeconds))
                            Text("·")
                            Text(String(format: "%.0f× real-time", result.rtfx))
                                .foregroundStyle(WhisperloomTheme.emerald)
                        }
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        exportButton("Copy Text") {
                            copyToClipboard(result.fullText)
                        }
                        exportButton("Save .md") {
                            saveExport(content: result.markdownExport, defaultName: baseName(result.fileName) + ".md", type: .plainText)
                        }
                        exportButton("Save .srt") {
                            saveExport(content: result.srtExport, defaultName: baseName(result.fileName) + ".srt", type: .plainText)
                        }
                    }
                }

                if !result.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Summary")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        Text(result.summary)
                            .font(.system(size: 13.5))
                            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 10))
                }

                Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(result.blocks) { block in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(TranscribedMediaResult.formatShortTime(block.startTime))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                .frame(width: 44, alignment: .leading)

                            Text(block.text)
                                .font(.system(size: 13.5))
                                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                                .lineSpacing(3)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    private func exportButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background {
                Capsule(style: .continuous)
                    .fill(WhisperloomTheme.recessed(scheme))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.5)
                    }
            }
    }

    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .movie, .mpeg4Audio, .mp3, .wav]
        if panel.runModal() == .OK, let url = panel.url {
            startTranscription(url: url)
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                startTranscription(url: url)
            }
        }
        return true
    }

    private func startTranscription(url: URL) {
        Task {
            await coordinator.mediaStudio.transcribeFile(
                url: url,
                preferredEngine: coordinator.store.preferences.selectedEngine,
                vocabulary: coordinator.store.vocabulary
            )
            selectedResultID = coordinator.mediaStudio.results.first?.id
        }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func saveExport(content: String, defaultName: String, type: UTType) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [type]
        if panel.runModal() == .OK, let url = panel.url {
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func baseName(_ filename: String) -> String {
        URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
    }
}
