import AppKit
import SwiftUI
import WhisperloomCore

struct MenuBarPopoverView: View {
    @Environment(\.openWindow) private var openWindow
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 7) {
                    Circle()
                        .fill(coordinator.phase.isRecordingOrBusy ? Color.red : (coordinator.permissions.coreDictationReady ? Color.green : Color.orange))
                        .frame(width: 7, height: 7)
                    Text("Whisperloom")
                        .font(.headline)
                }

                Spacer()

                Text(String(format: "%.0f MB", coordinator.footprintMB))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                coordinator.toggleDictationFromUI()
            } label: {
                HStack {
                    Image(systemName: coordinator.phase.isRecordingOrBusy ? "stop.fill" : "mic.fill")
                        .foregroundStyle(coordinator.phase.isRecordingOrBusy ? Color.red : Color.accentColor)
                    Text(coordinator.phase.isRecordingOrBusy ? "Stop & Paste" : "Start Dictation")
                        .font(.callout.weight(.medium))
                    Spacer()
                    KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            if !coordinator.store.history.isEmpty {
                Divider()

                VStack(spacing: 4) {
                    ForEach(coordinator.store.history.prefix(4)) { rec in
                        if !rec.finalText.isEmpty {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(rec.finalText, forType: .string)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Text(rec.finalText)
                                        .font(.callout)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if rec.wordsPerMinute > 0 {
                                        Text("\(rec.wordsPerMinute)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("Click to copy")
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("Open Whisperloom") {
                    openWorkspace(.home)
                }
                .buttonStyle(.plain)
                .font(.callout.weight(.medium))

                Spacer()

                Button("Settings") {
                    openWorkspace(.settings)
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 296)
        .onAppear {
            Task { await coordinator.refreshSiliconTelemetry() }
        }
    }

    private func openWorkspace(_ section: WorkspaceSection) {
        selectedSection = section
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "workspace")
    }
}
