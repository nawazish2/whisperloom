import AppKit
import SwiftUI
import WhisperloomCore

struct MenuBarPopoverView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openWindow) private var openWindow
    let coordinator: WhisperloomSessionCoordinator
    @Binding var selectedSection: WorkspaceSection

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 7) {
                    Circle()
                        .fill(coordinator.phase.isRecordingOrBusy ? WhisperloomTheme.accent : (coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : WhisperloomTheme.accent))
                        .frame(width: 6.5, height: 6.5)
                    Text("Whisperloom")
                        .font(WhisperloomTheme.displayTitle(16))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                }

                Spacer()

                Text(String(format: "%.0f MB", coordinator.footprintMB))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            }

            Button {
                coordinator.toggleDictationFromUI()
            } label: {
                HStack {
                    Image(systemName: coordinator.phase.isRecordingOrBusy ? "stop.fill" : "mic.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WhisperloomTheme.accent)
                    Text(coordinator.phase.isRecordingOrBusy ? "Stop & Paste" : "Start Dictation")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    Spacer()
                    KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.5)
                }
            }
            .buttonStyle(.plain)

            if !coordinator.store.history.isEmpty {
                Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5)

                VStack(spacing: 5) {
                    ForEach(coordinator.store.history.prefix(4)) { rec in
                        if !rec.finalText.isEmpty {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(rec.finalText, forType: .string)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Text(rec.finalText)
                                        .font(.system(size: 12))
                                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if rec.wordsPerMinute > 0 {
                                        Text("\(rec.wordsPerMinute)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6.5)
                                .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .help("Click to copy")
                        }
                    }
                }
            }

            Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5)

            HStack {
                Button("Open Whisperloom") {
                    openWorkspace(.home)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                Spacer()

                Button("Settings") {
                    openWorkspace(.settings)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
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
