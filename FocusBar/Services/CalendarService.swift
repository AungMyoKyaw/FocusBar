import Foundation
import EventKit

struct UpcomingMeeting: Equatable, Sendable {
    let title: String
    let startDate: Date

    func minutesUntilStart(from now: Date = Date()) -> Int {
        max(0, Int(ceil(startDate.timeIntervalSince(now) / 60.0)))
    }

    func suggestedFocusMinutes(from now: Date = Date(), bufferMinutes: Int = 2) -> Int? {
        let available = minutesUntilStart(from: now) - bufferMinutes
        guard available >= 5 else { return nil }
        return min(available, 90)
    }
}

final class CalendarService {
    private let eventStore = EKEventStore()
    var isAuthorized: Bool = false

    init() {
        checkAuthorization()
    }

    func checkAuthorization() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14, *) {
            isAuthorized = status == .fullAccess || status == .writeOnly
        } else {
            isAuthorized = status == .authorized
        }
    }

    func requestAccess() async -> Bool {
        do {
            let granted: Bool
            if #available(macOS 14, *) {
                granted = try await eventStore.requestFullAccessToEvents()
            } else {
                granted = try await eventStore.requestAccess(to: .event)
            }
            await MainActor.run { isAuthorized = granted }
            LoggingService.logInfo("Calendar permission \(granted ? "granted" : "denied")", category: .permissions)
            return granted
        } catch {
            LoggingService.logError(.dataError("Calendar permission failed: \(error.localizedDescription)"), context: "CalendarService.requestAccess")
            return false
        }
    }

    func logCompletedSession(
        title: String,
        startDate: Date,
        endDate: Date,
        notes: String?,
        calendarName: String
    ) async {
        checkAuthorization()
        if !isAuthorized {
            let granted = await requestAccess()
            guard granted else { return }
        }

        let targetCalendar = findOrCreateCalendar(named: calendarName) ?? eventStore.defaultCalendarForNewEvents
        guard let targetCalendar else { return }

        let event = EKEvent(eventStore: eventStore)
        event.calendar = targetCalendar
        event.title = title
        event.startDate = startDate
        event.endDate = max(startDate.addingTimeInterval(60), endDate)
        event.notes = notes

        do {
            try eventStore.save(event, span: .thisEvent, commit: true)
            LoggingService.logInfo("Logged focus block to calendar '\(targetCalendar.title)'", category: .data)
        } catch {
            LoggingService.logError(.dataError("Calendar save failed: \(error.localizedDescription)"), context: "CalendarService.logCompletedSession")
        }
    }

    func fetchNextUpcomingMeeting(withinMinutes window: Int = 90) -> UpcomingMeeting? {
        checkAuthorization()
        guard isAuthorized else { return nil }
        let now = Date()
        let end = now.addingTimeInterval(TimeInterval(window * 60))
        let predicate = eventStore.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = eventStore.events(matching: predicate)
            .filter { !$0.isAllDay && $0.startDate > now }
            .sorted { $0.startDate < $1.startDate }

        guard let next = events.first else { return nil }
        let trimmedTitle = next.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (trimmedTitle?.isEmpty == false) ? trimmedTitle : nil
        return UpcomingMeeting(
            title: title ?? "Upcoming Meeting",
            startDate: next.startDate
        )
    }

    private func findOrCreateCalendar(named name: String) -> EKCalendar? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let existing = eventStore.calendars(for: .event).first(where: { $0.title == trimmed }) {
            return existing
        }

        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = trimmed
        calendar.source = eventStore.defaultCalendarForNewEvents?.source
            ?? eventStore.sources.first(where: { $0.sourceType == .local || $0.sourceType == .calDAV })

        do {
            try eventStore.saveCalendar(calendar, commit: true)
            return calendar
        } catch {
            LoggingService.logDebug("Could not create calendar '\(trimmed)', falling back to default", category: .data)
            return nil
        }
    }
}
