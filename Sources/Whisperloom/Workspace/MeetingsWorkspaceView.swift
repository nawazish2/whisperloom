import SwiftUI
import WhisperloomCore

struct MeetingsWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator

    @State private var draftMeetingTitle = ""
    @State private var selectedMeetingID: UUID?
    @State private var askInput = ""

    private var displayedMeeting: MeetingRecord? {
        if coordinator.meetings.isRecording {
            return coordinator.meetings.activeMeeting
        }
        if let id = selectedMeetingID,
           let found = coordinator.store.meetings.first(where: { $0.id == id }) {
            return found
        }
        return coordinator.store.meetings.first
    }

    var body: some View {
        if coordinator.store.meetings.isEmpty && !coordinator.meetings.isRecording {
            emptyEditorialHero
        } else {
            activeMeetingsStudio
        }
    }

    // MARK: - 1. Serene Empty State Hero (Zero Dead Grey Boxes)

    private var emptyEditorialHero: some View {
        VStack(spacing: 24) {
            Spacer()

            AcousticRingsEmblem(icon: "person.2.wave.2")

            VStack(spacing: 8) {
                Text("Capture the room, privately.")
                    .font(WhisperloomTheme.displayTitle(28))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                Text("Record your microphone and call participants simultaneously on Apple Silicon.\nNo cloud bots join your meeting. Summaries and Q&A stay on your Mac.")
                    .font(.system(size: 13))
                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 460)
            }

            HStack(spacing: 8) {
                capabilityPill("Mic · Me")
                capabilityPill("System Audio · Them")
                capabilityPill("Local Summaries")
            }

            WhisperloomSurface(padding: 8, cornerRadius: 999) {
                HStack(spacing: 10) {
                    TextField("Name your meeting (optional)...", text: $draftMeetingTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.leading, 12)
                        .onSubmit { startNewMeeting() }

                    WhisperloomPrimaryButton("Start Meeting", icon: "record.circle") {
                        startNewMeeting()
                    }
                }
            }
            .frame(maxWidth: 420)

            upcomingCalendarStrip
                .frame(maxWidth: 460)

            Spacer()
        }
        .onAppear {
            coordinator.calendarService.refreshAuthorizationState()
        }
        .padding(.horizontal, WhisperloomTheme.pageHorizontalPadding)
        .padding(.top, WhisperloomTheme.pageTopPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var upcomingCalendarStrip: some View {
        WhisperloomSurface(padding: 14, cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Today's Calendar", systemImage: "calendar")
                        .font(.callout.weight(.semibold))
                    Spacer()
                    if !coordinator.calendarService.authorizationGranted {
                        Button("Connect Calendar") {
                            Task { await coordinator.calendarService.requestAccessAndReload() }
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    } else {
                        Button("Refresh") {
                            coordinator.calendarService.reloadUpcoming()
                        }
                        .controlSize(.mini)
                        .buttonStyle(.borderless)
                    }
                }

                if coordinator.calendarService.authorizationGranted {
                    if coordinator.calendarService.upcomingMeetings.isEmpty {
                        Text("No upcoming meetings in the next 24 hours.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(coordinator.calendarService.upcomingMeetings.prefix(3)) { event in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(event.isHappeningNow ? Color.green : Color.accentColor.opacity(0.6))
                                    .frame(width: 6, height: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Text(event.startDate, style: .time)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Start Notes") {
                                    Task {
                                        await coordinator.meetings.startMeeting(
                                            title: event.title,
                                            preferredEngine: coordinator.store.preferences.selectedEngine,
                                            vocabulary: coordinator.store.vocabulary
                                        )
                                    }
                                }
                                .controlSize(.small)
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                } else {
                    Text("Optional. Reads your macOS Calendar locally to pre-title meeting notes in one click.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func capabilityPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background {
                Capsule(style: .continuous)
                    .fill(WhisperloomTheme.recessed(scheme))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.5)
                    }
            }
    }

    // MARK: - 2. Active & Archived Meetings Studio

    private var activeMeetingsStudio: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 12) {
                Text("Meetings")
                    .font(WhisperloomTheme.displayTitle(28))
                    .foregroundStyle(WhisperloomTheme.primaryInk(scheme))

                Spacer()

                if coordinator.meetings.isRecording {
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Circle().fill(WhisperloomTheme.accent).frame(width: 7, height: 7)
                            Text(MeetingSessionController.formatOffset(coordinator.meetings.elapsedSeconds))
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                        }

                        WhisperloomPrimaryButton("Stop & Summarize", icon: "stop.fill", isDestructiveActive: true) {
                            Task {
                                if let finished = await coordinator.meetings.stopAndFinalize(
                                    preferredEngine: coordinator.store.preferences.selectedEngine,
                                    vocabulary: coordinator.store.vocabulary
                                ) {
                                    coordinator.store.meetings.insert(finished, at: 0)
                                    selectedMeetingID = finished.id
                                }
                            }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        TextField("New meeting title...", text: $draftMeetingTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7.5)
                            .frame(width: 190)
                            .background {
                                Capsule(style: .continuous)
                                    .fill(WhisperloomTheme.recessed(scheme))
                                    .overlay {
                                        Capsule(style: .continuous)
                                            .strokeBorder(WhisperloomTheme.hairline(scheme), lineWidth: 0.5)
                                    }
                            }
                            .onSubmit { startNewMeeting() }

                        WhisperloomPrimaryButton("New Meeting", icon: "record.circle") {
                            startNewMeeting()
                        }
                    }
                }
            }

            if let banner = coordinator.meetings.statusBanner {
                HStack {
                    Text(banner)
                        .font(.system(size: 12))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    Spacer()
                    if !coordinator.permissions.screenAudioGranted {
                        Button("Allow System Audio") {
                            coordinator.permissions.requestSystemAudio()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 10))
            }

            HStack(alignment: .top, spacing: 18) {
                WhisperloomSurface(padding: 10, cornerRadius: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        if coordinator.meetings.isRecording, let live = coordinator.meetings.activeMeeting {
                            HStack(spacing: 7) {
                                Circle().fill(WhisperloomTheme.accent).frame(width: 6, height: 6)
                                Text(live.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WhisperloomTheme.accentSoft, in: .rect(cornerRadius: 9))
                        }

                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(coordinator.store.meetings) { item in
                                    let active = !coordinator.meetings.isRecording && displayedMeeting?.id == item.id
                                    Button {
                                        selectedMeetingID = item.id
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                                                .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                                                .lineLimit(1)
                                            Text(item.startedAt.formatted(date: .abbreviated, time: .shortened))
                                                .font(.system(size: 11))
                                                .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                        }
                                        .padding(9)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(active ? WhisperloomTheme.recessed(scheme) : Color.clear, in: .rect(cornerRadius: 9))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: 214)

                if let meeting = displayedMeeting {
                    meetingDetail(meeting)
                }
            }
        }
        .padding(.horizontal, WhisperloomTheme.pageHorizontalPadding)
        .padding(.top, WhisperloomTheme.pageTopPadding)
        .padding(.bottom, 28)
        .frame(maxWidth: WhisperloomTheme.pageMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func meetingDetail(_ meeting: MeetingRecord) -> some View {
        WhisperloomSurface(padding: 20, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(meeting.title)
                        .font(WhisperloomTheme.displayTitle(20))
                        .foregroundStyle(WhisperloomTheme.primaryInk(scheme))
                    Spacer()
                    if coordinator.meetings.isSynthesizing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Summarizing...")
                                .font(.system(size: 11.5))
                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        }
                    } else if !coordinator.meetings.isRecording {
                        Button("Delete") {
                            coordinator.store.meetings.removeAll { $0.id == meeting.id }
                            selectedMeetingID = coordinator.store.meetings.first?.id
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !meeting.summary.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Summary")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                Text(meeting.summary)
                                    .font(.system(size: 13.5))
                                    .lineSpacing(3)
                                    .textSelection(.enabled)

                                if !meeting.actionItems.isEmpty {
                                    Text("Action items")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                        .padding(.top, 6)
                                    ForEach(meeting.actionItems, id: \.self) { item in
                                        Text("• \(item)")
                                            .font(.system(size: 13))
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 11))
                        }

                        if meeting.segments.isEmpty {
                            Text(coordinator.meetings.isRecording ? "Listening on Apple Neural Engine..." : "No speech captured.")
                                .font(.system(size: 13))
                                .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                        } else {
                            ForEach(meeting.segments) { seg in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(MeetingSessionController.formatOffset(seg.timestampOffset))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(WhisperloomTheme.tertiaryInk(scheme))
                                        .frame(width: 40, alignment: .leading)

                                    Text(seg.speaker.rawValue)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(seg.speaker == .me ? WhisperloomTheme.primaryInk(scheme) : WhisperloomTheme.accent)
                                        .frame(width: 38, alignment: .leading)

                                    Text(seg.text)
                                        .font(.system(size: 13.5))
                                        .textSelection(.enabled)
                                }
                            }
                        }

                        if !meeting.qaHistory.isEmpty {
                            Rectangle().fill(WhisperloomTheme.hairline(scheme)).frame(height: 0.5)
                            ForEach(meeting.qaHistory) { qa in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(qa.question)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(qa.answer)
                                        .font(.system(size: 13))
                                        .foregroundStyle(WhisperloomTheme.secondaryInk(scheme))
                                        .textSelection(.enabled)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(WhisperloomTheme.recessed(scheme), in: .rect(cornerRadius: 10))
                            }
                        }
                    }
                }

                if !coordinator.meetings.isRecording && !meeting.segments.isEmpty {
                    HStack(spacing: 8) {
                        TextField("Ask this meeting...", text: $askInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(WhisperloomTheme.recessed(scheme), in: .capsule)
                            .onSubmit { submitAsk(for: meeting) }

                        WhisperloomPrimaryButton(coordinator.meetings.isAnsweringQuestion ? "..." : "Ask") {
                            submitAsk(for: meeting)
                        }
                        .disabled(askInput.trimmingCharacters(in: .whitespaces).isEmpty || coordinator.meetings.isAnsweringQuestion)
                    }
                }
            }
        }
    }

    private func startNewMeeting() {
        let title = draftMeetingTitle
        draftMeetingTitle = ""
        Task {
            await coordinator.meetings.startMeeting(
                title: title,
                preferredEngine: coordinator.store.preferences.selectedEngine,
                vocabulary: coordinator.store.vocabulary
            )
        }
    }

    private func submitAsk(for meeting: MeetingRecord) {
        let q = askInput
        askInput = ""
        Task {
            guard let qa = await coordinator.meetings.askQuestion(q, on: meeting),
                  let idx = coordinator.store.meetings.firstIndex(where: { $0.id == meeting.id }) else { return }
            coordinator.store.meetings[idx].qaHistory.append(qa)
        }
    }
}
