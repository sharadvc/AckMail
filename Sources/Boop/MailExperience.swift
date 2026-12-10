import EventKit
import Foundation

/// Keep the effective setting valid even when an old backup contains a bad value.
enum MailDeliveryPreferences {
    static func validatedUndoSeconds(_ value: Int?) -> Int {
        guard let value, [0, 5, 10, 15, 20, 30].contains(value) else { return 10 }
        return value
    }
    static var undoSeconds: Int {
        validatedUndoSeconds(UserDefaults.standard.object(forKey: "ackmail.undoSendSeconds") as? Int)
    }
}

@MainActor
final class CalendarIntegration {
    static let shared = CalendarIntegration()
    private let store = EKEventStore()

    /// EventKit uses inclusive end dates for all-day events, whereas RFC 5545 DTEND is exclusive.
    nonisolated static func eventKitEndDate(start: Date, end: Date?, allDay: Bool) -> Date {
        if allDay {
            if let end, end > start {
                // Convert exclusive RFC 5545 DTEND (e.g. next day 00:00) to inclusive last day.
                let inclusive = end.addingTimeInterval(-1)
                return max(start, inclusive)
            }
            return start
        }
        if let end, end > start { return end }
        return start.addingTimeInterval(3600)
    }

    /// Write-only permission never exposes the user's existing appointments to AckMail.
    func add(_ invitation: MailCalendarEvent) async throws {
        guard try await store.requestWriteOnlyAccessToEvents() else {
            throw MailError("Calendar access was declined. Enable it in System Settings → Privacy & Security → Calendars.")
        }
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw MailError("Choose a default calendar in Calendar before adding an invitation.")
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = invitation.title
        event.location = invitation.location
        event.startDate = invitation.start
        event.isAllDay = invitation.allDay
        event.endDate = Self.eventKitEndDate(start: invitation.start, end: invitation.end, allDay: invitation.allDay)
        event.notes = "Added from an email invitation in AckMail. Organizer: \(invitation.message.sender)." + (invitation.recurring ? " This is one occurrence of a recurring invitation." : "")
        try store.save(event, span: .thisEvent, commit: true)
    }
}
