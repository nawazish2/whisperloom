import EventKit
import Foundation

public struct UpcomingCalendarMeeting: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let attendeeNames: [String]

    public var isHappeningNow: Bool {
        let now = Date()
        return startDate <= now && endDate >= now
    }
}

/// Optional local macOS Calendar reader (`EventKit`) for naming meeting notes and showing today's schedule.
/// Never modifies calendars and never sends calendar data off-device.
@MainActor
public final class CalendarMeetingsService {
    private let store = EKEventStore()
    public private(set) var authorizationGranted: Bool = false
    public private(set) var upcomingMeetings: [UpcomingCalendarMeeting] = []

    public init() {
        refreshAuthorizationState()
    }

    public func refreshAuthorizationState() {
        let status = EKEventStore.authorizationStatus(for: .event)
        authorizationGranted = (status == .fullAccess)
        if authorizationGranted {
            reloadUpcoming()
        }
    }

    public func requestAccessAndReload() async {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        authorizationGranted = granted
        if granted {
            reloadUpcoming()
        }
    }

    public func reloadUpcoming() {
        guard authorizationGranted else {
            upcomingMeetings = []
            return
        }
        let now = Date()
        let start = Calendar.current.date(byAdding: .minute, value: -30, to: now) ?? now
        let end = Calendar.current.date(byAdding: .hour, value: 24, to: now) ?? now
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate >= now }
            .sorted { $0.startDate < $1.startDate }

        upcomingMeetings = events.prefix(6).map { event in
            let names = (event.attendees ?? []).compactMap(\.name).filter { !$0.isEmpty }
            return UpcomingCalendarMeeting(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? event.title : "Untitled Meeting",
                startDate: event.startDate,
                endDate: event.endDate,
                attendeeNames: names
            )
        }
    }
}
