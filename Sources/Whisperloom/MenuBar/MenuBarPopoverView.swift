import AppKit
import SwiftUI
import WhisperloomCore

struct MenuBarPopoverView: View {
    let coordinator: WhisperloomSessionCoordinator
    let onOpenWorkspace: (WorkspaceSection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(coordinator.phase.isRecordingOrBusy ? Color.red : (coordinator.permissions.coreDictationReady ? WhisperloomTheme.emerald : Color.orange))
                        .frame(width: 7, height: 7)
                    Text("Whisperloom")
                        .font(.system(size: 13.5, weight: .semibold))
                }

                Spacer()

                Text(String(format: "%.0f MB · ANE", max(coordinator.footprintMB, 35)))
                    .font(WhisperloomTheme.telemetry(11))
                    .foregroundStyle(.secondary)
            }

            Button {
                coordinator.toggleDictationFromUI()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: coordinator.phase.isRecordingOrBusy ? "stop.fill" : "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(coordinator.phase.isRecordingOrBusy ? Color.red : Color.accentColor)
                    Text(coordinator.phase.isRecordingOrBusy ? "Finish & Insert" : "Start Dictation")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    KeycapBadge(coordinator.store.preferences.shortcut.pillGlyph)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8.5)
                .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.75)
                }
            }
            .buttonStyle(.plain)

            if !coordinator.store.history.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    Text("Recent")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 2)

                    ForEach(coordinator.store.history.prefix(3)) { rec in
                        if !rec.finalText.isEmpty {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(rec.finalText, forType: .string)
                            } label: {
                                HStack(alignment: .center, spacing: 8) {
                                    AppIconBadge(bundleID: rec.appBundleID, size: 16)
                                    Text(rec.finalText)
                                        .font(.system(size: 12.5))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if rec.wordsPerMinute > 0 {
                                        Text("\(rec.wordsPerMinute)")
                                            .font(WhisperloomTheme.telemetry(10.5))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 7.5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("Click to copy")
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("Dashboard") {
                    onOpenWorkspace(.home)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))

                Spacer()

                Button("History") {
                    onOpenWorkspace(.history)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

                Spacer()

                Button("Settings") {
                    onOpenWorkspace(.settings)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 304)
        .onAppear {
            Task { await coordinator.refreshSiliconTelemetry() }
        }
    }
}
