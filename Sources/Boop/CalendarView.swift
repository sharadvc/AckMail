import SwiftUI

struct MailCalendarEvent: Identifiable {
    enum Kind: String, Equatable, Sendable {
        case invitation
        case billReminder
        case event

        var label: String {
            switch self {
            case .invitation: return "Invitation"
            case .billReminder: return "Bill Reminder"
            case .event: return "Event"
            }
        }
    }

    let id: String
    let title: String
    let start: Date
    let end: Date?
    let allDay: Bool
    let location: String
    let message: MailMessage
    let recurring: Bool
    let uid: String
    var sequence: Int = 0
    var kind: Kind = .invitation
    let recurrenceIDLine: String?
    let organizerLine: String?
    let attendeeLines: [String]

    var organizerDisplay: String {
        if let line = organizerLine, let cnRange = line.range(of: "CN=", options: .caseInsensitive) {
            let tail = line[cnRange.upperBound...]
            let value: String
            if tail.first == "\"" {
                let afterQuote = tail.dropFirst()
                value = String(afterQuote.prefix { $0 != "\"" })
            } else {
                value = String(tail.prefix { $0 != ";" && $0 != ":" })
            }
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { return cleaned }
        }
        return message.sender
    }

    func myStatus(ownAddresses: Set<String>) -> CalendarReplyStatus? {
        for line in attendeeLines {
            let value = MailCalendarIndex.contentValue(line)
            let address = value.replacingOccurrences(of: "mailto:", with: "", options: .caseInsensitive)
            let matched = MIME.emailAddresses(address).contains { ownAddresses.contains($0.lowercased()) }
            guard matched else { continue }
            guard let sep = MailCalendarIndex.contentSeparator(in: line) else { continue }
            let head = String(line[..<sep]).uppercased()
            if head.contains("PARTSTAT=ACCEPTED") { return .accepted }
            if head.contains("PARTSTAT=TENTATIVE") { return .tentative }
            if head.contains("PARTSTAT=DECLINED") { return .declined }
        }
        return nil
    }
}

enum CalendarReplyStatus: Equatable {
    case accepted, tentative, declined
    var iCalendarValue: String {
        switch self { case .accepted: return "ACCEPTED"; case .tentative: return "TENTATIVE"; case .declined: return "DECLINED" }
    }
    var subjectPrefix: String {
        switch self { case .accepted: return "Accepted"; case .tentative: return "Tentative"; case .declined: return "Declined" }
    }
    var badgeLabel: String {
        switch self { case .accepted: return "Accepted"; case .tentative: return "Maybe"; case .declined: return "Declined" }
    }
    var message: String {
        switch self { case .accepted: return "I’ve accepted this invitation."; case .tentative: return "I may attend this invitation."; case .declined: return "I can’t attend this invitation." }
    }
}

enum MailCalendarIndex {
    /// CLDR Windows-to-IANA timezone map so Outlook, Microsoft 365, Exchange, and Teams invitations resolve accurately.
    private static let windowsTimeZones: [String: String] = [
        "utc": "UTC",
        "coordinated universal time": "UTC",
        "gmt standard time": "Europe/London",
        "greenwich standard time": "Atlantic/Reykjavik",
        "w. europe standard time": "Europe/Berlin",
        "central europe standard time": "Europe/Budapest",
        "central european standard time": "Europe/Warsaw",
        "romance standard time": "Europe/Paris",
        "e. europe standard time": "Europe/Chisinau",
        "fle standard time": "Europe/Kiev",
        "gtb standard time": "Europe/Bucharest",
        "turkey standard time": "Europe/Istanbul",
        "russian standard time": "Europe/Moscow",
        "eastern standard time": "America/New_York",
        "us eastern standard time": "America/Indiana/Indianapolis",
        "central standard time": "America/Chicago",
        "central standard time (mexico)": "America/Mexico_City",
        "canada central standard time": "America/Regina",
        "mountain standard time": "America/Denver",
        "us mountain standard time": "America/Phoenix",
        "pacific standard time": "America/Los_Angeles",
        "alaskan standard time": "America/Anchorage",
        "hawaiian standard time": "Pacific/Honolulu",
        "atlantic standard time": "America/Halifax",
        "newfoundland standard time": "America/St_Johns",
        "sa pacific standard time": "America/Bogota",
        "e. south america standard time": "America/Sao_Paulo",
        "argentina standard time": "America/Buenos_Aires",
        "india standard time": "Asia/Kolkata",
        "sri lanka standard time": "Asia/Colombo",
        "nepal standard time": "Asia/Kathmandu",
        "pakistan standard time": "Asia/Karachi",
        "arabian standard time": "Asia/Dubai",
        "arab standard time": "Asia/Riyadh",
        "israel standard time": "Asia/Jerusalem",
        "egypt standard time": "Africa/Cairo",
        "south africa standard time": "Africa/Johannesburg",
        "e. africa standard time": "Africa/Nairobi",
        "singapore standard time": "Asia/Singapore",
        "china standard time": "Asia/Shanghai",
        "taipei standard time": "Asia/Taipei",
        "tokyo standard time": "Asia/Tokyo",
        "korea standard time": "Asia/Seoul",
        "se asia standard time": "Asia/Bangkok",
        "aus eastern standard time": "Australia/Sydney",
        "cen. australia standard time": "Australia/Adelaide",
        "e. australia standard time": "Australia/Brisbane",
        "w. australia standard time": "Australia/Perth",
        "new zealand standard time": "Pacific/Auckland",
        "samoa standard time": "Pacific/Apia",
        "central america standard time": "America/Guatemala",
        "west asia standard time": "Asia/Tashkent",
        "central asia standard time": "Asia/Almaty",
        "bangladesh standard time": "Asia/Dhaka",
        "myanmar standard time": "Asia/Rangoon"
    ]

    private static let calendarRawMarkers: [Data] = [
        Data("vcalendar".utf8),
        Data("text/calendar".utf8),
        Data("application/ics".utf8),
        Data("text/x-vcalendar".utf8),
        Data(".ics".utf8)
    ]

    private static func mightContainCalendar(_ raw: Data) -> Bool {
        guard !raw.isEmpty else { return false }
        // Case-insensitive fast byte scan on UTF-8/ASCII header+body without decoding full MIME tree.
        let lower = Data(raw.prefix(min(raw.count, 512_000)).map { ($0 >= 65 && $0 <= 90) ? ($0 + 32) : $0 })
        for marker in calendarRawMarkers {
            if lower.range(of: marker) != nil { return true }
        }
        return false
    }

    private struct ParsedVEvent {
        let id: String
        let accountID: UUID
        let uid: String
        let instance: String
        let isOverride: Bool
        let recurrenceDate: Date?
        let sequence: Int
        let stamp: Date
        let cancelled: Bool
        let title: String
        let start: Date?
        let end: Date?
        let allDay: Bool
        let location: String
        let message: MailMessage
        let rrule: String?
        let exdates: [Date]
        let kind: MailCalendarEvent.Kind
        let recurrenceIDLine: String?
        let organizerLine: String?
        let attendeeLines: [String]
    }

    static func events(inParsed parsed: MIME.Parsed, message: MailMessage, referenceDate: Date = Date()) -> [MailCalendarEvent] {
        let files = parsed.calendars + parsed.attachments.filter { $0.name.lowercased().hasSuffix(".ics") }.map(\.data)
        guard !files.isEmpty else { return [] }
        var versions: [String: (sequence: Int, stamp: Date)] = [:]
        var latest: [String: ParsedVEvent] = [:]
        ingestCalendarFiles(files, message: message, versions: &versions, latest: &latest)
        return finalizeEvents(latest: latest, referenceDate: referenceDate)
    }

    static func events(in messages: [MailMessage], suppliedBodies: [String: Data] = [:], referenceDate: Date = Date()) -> [MailCalendarEvent] {
        var versions: [String: (sequence: Int, stamp: Date)] = [:]
        var latest: [String: ParsedVEvent] = [:]
        // Cache directory listings ONCE per account instead of O(N) filesystem calls.
        var cachedKeysByAccount: [UUID: Set<String>] = [:]
        for message in messages.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
            if message.role == .trash || message.role == .junk || message.role == .drafts { continue }
            let supplied = suppliedBodies[message.id]
            if supplied == nil {
                let keys: Set<String>
                if let existing = cachedKeysByAccount[message.accountID] {
                    keys = existing
                } else {
                    let loaded = OfflineBodyStore.cachedKeys(accountID: message.accountID)
                    cachedKeysByAccount[message.accountID] = loaded
                    keys = loaded
                }
                guard keys.contains(OfflineBodyStore.cacheKey(for: message.id, accountID: message.accountID)) else { continue }
            }
            guard let raw = supplied ?? OfflineBodyStore.read(message.id, accountID: message.accountID),
                  OfflineBodyStore.matches(raw, expectedMessageID: message.messageID) else { continue }
            if supplied == nil, !mightContainCalendar(raw) { continue }
            let parsed = MIME.parse(raw)
            let files = parsed.calendars + parsed.attachments.filter { $0.name.lowercased().hasSuffix(".ics") }.map(\.data)
            guard !files.isEmpty else { continue }
            ingestCalendarFiles(files, message: message, versions: &versions, latest: &latest)
        }
        return finalizeEvents(latest: latest, referenceDate: referenceDate)
    }

    private static func ingestCalendarFiles(
        _ files: [Data],
        message: MailMessage,
        versions: inout [String: (sequence: Int, stamp: Date)],
        latest: inout [String: ParsedVEvent]
    ) {
        for data in files {
            let text = MIME.str(data)
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .replacingOccurrences(of: "\n ", with: "")
                .replacingOccurrences(of: "\n\t", with: "")
            let calendarLines = text.components(separatedBy: "\n")
            let method = calendarLines
                .first { $0.uppercased().hasPrefix("METHOD:") }
                .map { String($0.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            if method == "REPLY" || method == "COUNTER" { continue }
            let cancelledMessage = method == "CANCEL"
            let vtimezones = parseVTimeZones(in: text)

            for component in text.components(separatedBy: "BEGIN:VEVENT").dropFirst() {
                let rawBody = component.components(separatedBy: "END:VEVENT").first ?? ""
                let bodyLines = stripValarms(from: rawBody.components(separatedBy: "\n"))
                var fields: [String: (String, String)] = [:]
                var exdateFields: [(String, String)] = []
                var attendees: [String] = []
                for line in bodyLines {
                    guard let colon = contentSeparator(in: line) else { continue }
                    let head = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                    let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    let key = head.components(separatedBy: ";").first?.uppercased() ?? ""
                    if key == "ATTENDEE" {
                        attendees.append("\(head):\(value)")
                    } else if key == "EXDATE" {
                        exdateFields.append((head, value))
                    }
                    if fields[key] == nil { fields[key] = (head, value) }
                }
                let uid = fields["UID"]?.1.trimmingCharacters(in: .whitespacesAndNewlines) ?? message.id
                let recurrenceField = fields["RECURRENCE-ID"]
                let instance = recurrenceField?.1.trimmingCharacters(in: .whitespacesAndNewlines) ?? "master"
                let id = "\(message.accountID.uuidString)|\(uid)|\(instance)"
                let sequence = Int(fields["SEQUENCE"]?.1.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0") ?? 0
                let stamp = fields["DTSTAMP"].flatMap { date($0, vtimezones: vtimezones) } ?? message.date ?? .distantPast
                if let previous = versions[id], previous.sequence > sequence || (previous.sequence == sequence && previous.stamp >= stamp) {
                    continue
                }
                let isCancelled = cancelledMessage || fields["STATUS"]?.1.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "CANCELLED"
                versions[id] = (sequence, stamp)
                let recDate = recurrenceField.flatMap { date($0, vtimezones: vtimezones) }
                if isCancelled {
                    latest[id] = ParsedVEvent(
                        id: id, accountID: message.accountID, uid: uid, instance: instance,
                        isOverride: recurrenceField != nil, recurrenceDate: recDate,
                        sequence: sequence, stamp: stamp, cancelled: true,
                        title: "", start: nil, end: nil, allDay: false, location: "",
                        message: message, rrule: nil, exdates: [], kind: .invitation,
                        recurrenceIDLine: recurrenceField.map { "\($0.0):\($0.1)" },
                        organizerLine: nil, attendeeLines: []
                    )
                    continue
                }
                guard let startField = fields["DTSTART"], let start = date(startField, vtimezones: vtimezones) else { continue }
                var end = fields["DTEND"].flatMap { date($0, vtimezones: vtimezones) }
                if end == nil, let durationStr = fields["DURATION"]?.1, let seconds = parseDuration(durationStr), seconds > 0 {
                    end = start.addingTimeInterval(seconds)
                }
                let explicitAllDay = startField.0.uppercased().contains("VALUE=DATE") || startField.1.trimmingCharacters(in: .whitespacesAndNewlines).count == 8
                let fullDaySpan: Bool = {
                    guard let end else { return false }
                    let cal = Calendar.current
                    let comps = cal.dateComponents([.hour, .minute], from: start)
                    let span = end.timeIntervalSince(start)
                    return comps.hour == 0 && comps.minute == 0 && span >= 86_000 && span <= 86_400
                }()
                let allDay = explicitAllDay || fullDaySpan
                var exdates: [Date] = []
                for exField in exdateFields {
                    for part in exField.1.split(separator: ",") {
                        if let d = date((exField.0, String(part)), vtimezones: vtimezones) { exdates.append(d) }
                    }
                }
                let title = unescape(fields["SUMMARY"]?.1 ?? message.subject)
                let organizerLine = fields["ORGANIZER"].map { "\($0.0):\($0.1)" }
                let kind = classifyEventKind(method: method, title: title, message: message, hasOrganizer: organizerLine != nil, hasAttendees: !attendees.isEmpty)
                latest[id] = ParsedVEvent(
                    id: id, accountID: message.accountID, uid: uid, instance: instance,
                    isOverride: recurrenceField != nil, recurrenceDate: recDate,
                    sequence: sequence, stamp: stamp, cancelled: false,
                    title: title, start: start, end: end, allDay: allDay,
                    location: fields["LOCATION"].map { unescape($0.1) } ?? "",
                    message: message,
                    rrule: fields["RRULE"]?.1,
                    exdates: exdates,
                    kind: kind,
                    recurrenceIDLine: recurrenceField.map { "\($0.0):\($0.1)" },
                    organizerLine: organizerLine,
                    attendeeLines: attendees
                )
            }
        }
    }

    private static func finalizeEvents(latest: [String: ParsedVEvent], referenceDate: Date) -> [MailCalendarEvent] {
        // Track cancelled masters and overridden/cancelled specific recurrence instances per (accountID, uid).
        var cancelledMasters: Set<String> = []
        var suppressedInstances: [String: [Date]] = [:]
        for item in latest.values {
            let masterKey = "\(item.accountID.uuidString)|\(item.uid)"
            if !item.isOverride && item.cancelled {
                cancelledMasters.insert(masterKey)
            } else if item.isOverride, let recDate = item.recurrenceDate {
                suppressedInstances[masterKey, default: []].append(recDate)
            }
        }

        let windowStart = referenceDate.addingTimeInterval(-90 * 86_400)
        let windowEnd = referenceDate.addingTimeInterval(365 * 86_400)
        var result: [MailCalendarEvent] = []

        for item in latest.values {
            guard !item.cancelled, let start = item.start else { continue }
            let masterKey = "\(item.accountID.uuidString)|\(item.uid)"
            if item.isOverride && cancelledMasters.contains(masterKey) { continue }

            if let rrule = item.rrule, !item.isOverride {
                let duration: TimeInterval? = item.end.flatMap { $0 > start ? $0.timeIntervalSince(start) : nil }
                let occurrences = expandRRule(
                    rrule,
                    start: start,
                    allDay: item.allDay,
                    windowStart: windowStart,
                    windowEnd: windowEnd
                )
                let excluded = item.exdates + (suppressedInstances[masterKey] ?? [])
                var emittedAny = false
                for occStart in occurrences {
                    if isExcluded(occStart, excluded: excluded, allDay: item.allDay) { continue }
                    emittedAny = true
                    let occEnd = duration.map { occStart.addingTimeInterval($0) }
                    let occID = occStart == start ? item.id : "\(item.id)|\(Int(occStart.timeIntervalSince1970))"
                    result.append(MailCalendarEvent(
                        id: occID, title: item.title, start: occStart, end: occEnd, allDay: item.allDay,
                        location: item.location, message: item.message, recurring: true,
                        uid: item.uid, sequence: item.sequence, kind: item.kind, recurrenceIDLine: item.recurrenceIDLine,
                        organizerLine: item.organizerLine, attendeeLines: item.attendeeLines
                    ))
                }
                if !emittedAny, !isExcluded(start, excluded: excluded, allDay: item.allDay) {
                    result.append(MailCalendarEvent(
                        id: item.id, title: item.title, start: start, end: item.end, allDay: item.allDay,
                        location: item.location, message: item.message, recurring: true,
                        uid: item.uid, sequence: item.sequence, kind: item.kind, recurrenceIDLine: item.recurrenceIDLine,
                        organizerLine: item.organizerLine, attendeeLines: item.attendeeLines
                    ))
                }
            } else {
                result.append(MailCalendarEvent(
                    id: item.id, title: item.title, start: start, end: item.end, allDay: item.allDay,
                    location: item.location, message: item.message, recurring: item.rrule != nil,
                    uid: item.uid, sequence: item.sequence, kind: item.kind, recurrenceIDLine: item.recurrenceIDLine,
                    organizerLine: item.organizerLine, attendeeLines: item.attendeeLines
                ))
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    private static func classifyEventKind(
        method: String?,
        title: String,
        message: MailMessage,
        hasOrganizer: Bool,
        hasAttendees: Bool
    ) -> MailCalendarEvent.Kind {
        let haystack = "\(title) \(message.subject) \(message.sender) \(message.fromAddr)".lowercased()
        let billSignals = [
            "payment due", "bill pay", "billpay", "credit card", "statement due",
            "emi due", "autopay", "invoice due", "payment reminder", "bill reminder",
            "minimum due", "electricity bill", "broadband bill", "gas bill", "recharge due"
        ]
        if !hasAttendees, billSignals.contains(where: { haystack.contains($0) }) {
            return .billReminder
        }
        if method == "REQUEST" || (hasOrganizer && hasAttendees) {
            return .invitation
        }
        if billSignals.contains(where: { haystack.contains($0) }) {
            return .billReminder
        }
        return .event
    }

    private static func isExcluded(_ date: Date, excluded: [Date], allDay: Bool) -> Bool {
        guard !excluded.isEmpty else { return false }
        let cal = Calendar.current
        for ex in excluded {
            if allDay {
                if cal.isDate(date, inSameDayAs: ex) { return true }
            } else {
                if abs(date.timeIntervalSince(ex)) < 60 { return true }
            }
        }
        return false
    }

    /// Removes nested BEGIN:VALARM ... END:VALARM subcomponents so alarm properties cannot shadow VEVENT fields.
    private static func stripValarms(from lines: [String]) -> [String] {
        var out: [String] = []
        out.reserveCapacity(lines.count)
        var inAlarm = false
        for line in lines {
            let upper = line.trimmingCharacters(in: .whitespaces).uppercased()
            if upper == "BEGIN:VALARM" { inAlarm = true; continue }
            if upper == "END:VALARM" { inAlarm = false; continue }
            if !inAlarm { out.append(line) }
        }
        return out
    }

    /// Parses VTIMEZONE components inside an ICS file to build fallback TimeZone offsets for non-IANA TZIDs.
    private static func parseVTimeZones(in text: String) -> [String: TimeZone] {
        var map: [String: TimeZone] = [:]
        for block in text.components(separatedBy: "BEGIN:VTIMEZONE").dropFirst() {
            let body = block.components(separatedBy: "END:VTIMEZONE").first ?? ""
            var tzid: String?
            var offsetTo: String?
            for line in body.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let upper = trimmed.uppercased()
                if tzid == nil, upper.hasPrefix("TZID:") {
                    tzid = String(trimmed.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                } else if upper.hasPrefix("TZOFFSETTO:") {
                    offsetTo = String(trimmed.dropFirst(11)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if let tzid, let offsetTo, let seconds = parseUTCOffset(offsetTo), let tz = TimeZone(secondsFromGMT: seconds) {
                map[tzid.lowercased()] = tz
            }
        }
        return map
    }

    private static func parseUTCOffset(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 5, let signChar = s.first, (signChar == "+" || signChar == "-") else { return nil }
        let digits = String(s.dropFirst())
        guard digits.allSatisfy(\.isNumber) else { return nil }
        let hours = Int(digits.prefix(2)) ?? 0
        let mins = Int(digits.dropFirst(2).prefix(2)) ?? 0
        let secs = digits.count >= 6 ? (Int(digits.dropFirst(4).prefix(2)) ?? 0) : 0
        guard hours <= 18, mins < 60, secs < 60 else { return nil }
        let total = hours * 3600 + mins * 60 + secs
        return signChar == "-" ? -total : total
    }

    private static func resolveTimeZone(_ rawTZID: String, vtimezones: [String: TimeZone]) -> TimeZone? {
        let cleaned = rawTZID.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        if let direct = TimeZone(identifier: cleaned) { return direct }
        // Strip Mozilla/Thunderbird prefix like "/mozilla.org/20050126_1/America/New_York"
        if cleaned.hasPrefix("/"), let range = cleaned.range(of: "/", options: [], range: cleaned.index(after: cleaned.startIndex)..<cleaned.endIndex) {
            let rest = String(cleaned[range.upperBound...])
            if let slash = rest.firstIndex(of: "/") {
                let candidate = String(rest[rest.index(after: slash)...])
                if let tz = TimeZone(identifier: candidate) { return tz }
            }
        }
        let lower = cleaned.lowercased()
        if let mapped = windowsTimeZones[lower], let tz = TimeZone(identifier: mapped) { return tz }
        if let fromVTZ = vtimezones[lower] { return fromVTZ }
        if let abbr = TimeZone(abbreviation: cleaned.uppercased()) { return abbr }
        return nil
    }

    /// Parses RFC 5545 DURATION strings like PT1H, PT30M, P1DT2H, P1W.
    static func parseDuration(_ raw: String) -> TimeInterval? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("-") { return nil }
        if s.hasPrefix("+") { s.removeFirst() }
        guard s.hasPrefix("P") else { return nil }
        s.removeFirst()
        var inTime = false
        var numberBuffer = ""
        var total: TimeInterval = 0
        var parsedAny = false
        for ch in s {
            if ch == "T" { inTime = true; continue }
            if ch.isNumber { numberBuffer.append(ch); continue }
            guard let val = Double(numberBuffer), !numberBuffer.isEmpty else { return nil }
            numberBuffer = ""
            parsedAny = true
            switch (inTime, ch) {
            case (false, "W"): total += val * 7 * 86_400
            case (false, "D"): total += val * 86_400
            case (true, "H"): total += val * 3600
            case (true, "M"): total += val * 60
            case (true, "S"): total += val
            default: return nil
            }
        }
        return parsedAny ? total : nil
    }

    private static func expandRRule(
        _ rawRule: String,
        start: Date,
        allDay: Bool,
        windowStart: Date,
        windowEnd: Date
    ) -> [Date] {
        var params: [String: String] = [:]
        for part in rawRule.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { params[kv[0].uppercased()] = String(kv[1]).uppercased() }
        }
        guard let freq = params["FREQ"], ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"].contains(freq) else {
            return [start]
        }
        let interval = max(1, min(100, Int(params["INTERVAL"] ?? "1") ?? 1))
        let countLimit = params["COUNT"].flatMap(Int.init).map { max(1, min(500, $0)) }
        let untilDate = params["UNTIL"].flatMap { date(("UNTIL", $0), vtimezones: [:]) }
        let effectiveEnd = min(untilDate ?? windowEnd, windowEnd)
        let weekdayMap: [String: Int] = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        let byDays: [Int] = (params["BYDAY"] ?? "")
            .split(separator: ",")
            .compactMap { token -> Int? in
                let suffix = String(token.suffix(2))
                return weekdayMap[suffix]
            }
            .sorted()

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let timeComponents = cal.dateComponents([.hour, .minute, .second], from: start)
        var results: [Date] = []
        var totalGenerated = 0
        let maxIterations = 1500
        let maxStored = 200

        if freq == "WEEKLY", !byDays.isEmpty {
            // Walk week by week from start's week.
            guard let startWeek = cal.dateInterval(of: .weekOfYear, for: start)?.start else { return [start] }
            for step in 0..<maxIterations {
                guard let weekBase = cal.date(byAdding: .weekOfYear, value: step * interval, to: startWeek) else { break }
                if weekBase > effectiveEnd { break }
                for targetWeekday in byDays {
                    let baseWeekday = cal.component(.weekday, from: weekBase)
                    let dayOffset = (targetWeekday - baseWeekday + 7) % 7
                    guard let day = cal.date(byAdding: .day, value: dayOffset, to: weekBase) else { continue }
                    var comps = cal.dateComponents([.year, .month, .day], from: day)
                    if !allDay {
                        comps.hour = timeComponents.hour
                        comps.minute = timeComponents.minute
                        comps.second = timeComponents.second
                    }
                    guard let candidate = cal.date(from: comps) else { continue }
                    if candidate < start { continue }
                    if candidate > effectiveEnd { break }
                    totalGenerated += 1
                    if candidate >= windowStart || candidate == start {
                        results.append(candidate)
                        if results.count >= maxStored { return results }
                    }
                    if let countLimit, totalGenerated >= countLimit { return results }
                }
            }
            return results.isEmpty ? [start] : results
        }

        let component: Calendar.Component
        switch freq {
        case "DAILY": component = .day
        case "WEEKLY": component = .weekOfYear
        case "MONTHLY": component = .month
        default: component = .year
        }
        for step in 0..<maxIterations {
            guard let candidate = cal.date(byAdding: component, value: step * interval, to: start) else { break }
            if candidate > effectiveEnd { break }
            totalGenerated += 1
            if candidate >= windowStart || candidate == start {
                results.append(candidate)
                if results.count >= maxStored { break }
            }
            if let countLimit, totalGenerated >= countLimit { break }
        }
        return results.isEmpty ? [start] : results
    }

    static func contentValue(_ line: String) -> String {
        guard let separator = contentSeparator(in: line) else { return "" }
        return String(line[line.index(after: separator)...])
    }

    // Colons inside quoted parameters (CN="Team: West") are not value separators.
    static func contentSeparator(in line: String) -> String.Index? {
        var quoted = false
        for index in line.indices {
            if line[index] == "\"" { quoted.toggle() }
            if line[index] == ":", !quoted { return index }
        }
        return nil
    }

    private static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func date(_ field: (String, String), vtimezones: [String: TimeZone] = [:]) -> Date? {
        let value = field.1.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let tzRaw = field.0.components(separatedBy: ";").first(where: { $0.uppercased().hasPrefix("TZID=") }).map {
            String($0.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        let resolvedTZ: TimeZone?
        if value.hasSuffix("Z") {
            resolvedTZ = TimeZone(secondsFromGMT: 0)
        } else if let tzRaw {
            guard let tz = resolveTimeZone(tzRaw, vtimezones: vtimezones) else { return nil }
            resolvedTZ = tz
        } else {
            resolvedTZ = .current
        }
        let format = value.count == 8 ? "yyyyMMdd" : (value.hasSuffix("Z") ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd'T'HHmmss")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.isLenient = false
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = resolvedTZ
        f.dateFormat = format
        return f.date(from: value)
    }
}

struct MailCalendarView: View {
    enum AgendaScope: String, CaseIterable, Identifiable {
        case upcoming = "Upcoming"
        case day = "Selected Day"
        case all = "All"
        var id: String { rawValue }
    }

    enum CategoryFilter: String, CaseIterable, Identifiable {
        case invitations = "Invitations"
        case all = "All Events"
        case bills = "Bills & Reminders"
        var id: String { rawValue }
    }

    @ObservedObject var model: AppModel
    @State private var selected = Date()
    @State private var scope: AgendaScope = .upcoming
    @State private var categoryFilter: CategoryFilter = .all
    @State private var events: [MailCalendarEvent] = []
    @State private var loading = false
    @State private var status = "Checking calendar events"
    @State private var generation = UUID()
    @State private var scanTask: Task<Void, Never>?
    @State private var pendingNewMail = false
    @State private var addingEvents: Set<String> = []
    @State private var addedEvents: Set<String> = []
    @State private var rsvpOverrides: [String: CalendarReplyStatus] = [:]
    @State private var respondingEvents: Set<String> = []

    private var ownAddresses: Set<String> {
        Set(model.accounts.flatMap { acc in
            MIME.emailAddresses(acc.email) + MailAliasStore.aliases(for: acc.id).flatMap { MIME.emailAddresses($0.address) }
        }.map { $0.lowercased() })
    }

    private var filteredByCategory: [MailCalendarEvent] {
        switch categoryFilter {
        case .all: return events
        case .invitations: return events.filter { $0.kind == .invitation }
        case .bills: return events.filter { $0.kind == .billReminder || $0.kind == .event }
        }
    }

    private var invitationCount: Int { events.filter { $0.kind == .invitation }.count }
    private var billReminderCount: Int { events.filter { $0.kind == .billReminder || $0.kind == .event }.count }

    private var upcomingEvents: [MailCalendarEvent] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return filteredByCategory.filter { event in
            if let end = event.end, end > event.start { return end > startOfToday }
            return event.start >= startOfToday
        }
    }

    private var selectedDayEvents: [MailCalendarEvent] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: selected)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        return filteredByCategory.filter { event in
            if let eventEnd = event.end, eventEnd > event.start { return event.start < end && eventEnd > start }
            return event.start >= start && event.start < end
        }
    }

    private var visibleEvents: [MailCalendarEvent] {
        switch scope {
        case .upcoming: return upcomingEvents
        case .day: return selectedDayEvents
        case .all: return filteredByCategory.sorted { $0.start > $1.start }
        }
    }

    private var groupedVisibleEvents: [(day: Date, items: [MailCalendarEvent])] {
        let cal = Calendar.current
        var groups: [Date: [MailCalendarEvent]] = [:]
        for event in visibleEvents {
            let dayKey = cal.startOfDay(for: event.start)
            groups[dayKey, default: []].append(event)
        }
        let sortedDays = scope == .all ? groups.keys.sorted(by: >) : groups.keys.sorted(by: <)
        return sortedDays.map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.hairline)
            ScrollView {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) { datePanel.frame(width: 290); agenda }
                    VStack(alignment: .leading, spacing: 24) { datePanel.frame(maxWidth: .infinity); agenda }
                }
                .padding(28)
                .frame(maxWidth: 1150, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .background(Theme.canvas)
        .onAppear(perform: refresh)
        .onDisappear { generation = UUID(); scanTask?.cancel(); pendingNewMail = false }
        .onChange(of: model.filter) { _, _ in refresh() }
        .onChange(of: model.recentArrivals) { _, _ in
            if loading { pendingNewMail = true } else { refresh() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44).background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Calendar").font(.system(size: 23, weight: .bold))
                Text("Invitations and calendar reminders from your mail").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            if loading { ProgressView().controlSize(.small).help("Searching for calendar events") }
            Button(action: refresh) { Label("Refresh", systemImage: "arrow.clockwise") }
                .buttonStyle(.bordered).disabled(loading).help("Search mail for invitations")
        }.padding(.horizontal, 28).padding(.vertical, 20)
    }

    private var datePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("YOUR SCHEDULE").font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Today") {
                    selected = Date()
                    scope = .day
                }.buttonStyle(.borderless).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            DatePicker("Date", selection: $selected, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
                .onChange(of: selected) { _, _ in scope = .day }
            if !upcomingEvents.isEmpty {
                Divider().overlay(Theme.hairline)
                VStack(alignment: .leading, spacing: 8) {
                    Text("NEXT UP").font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(Theme.secondary)
                    ForEach(upcomingEvents.prefix(4)) { event in
                        Button {
                            selected = event.start
                            scope = .day
                        } label: {
                            HStack(spacing: 8) {
                                Text(event.start.formatted(.dateTime.month(.abbreviated).day()))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(kindAccent(event.kind))
                                    .frame(width: 44, alignment: .leading)
                                Text(event.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Theme.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Divider().overlay(Theme.hairline)
            Label(status, systemImage: loading ? "arrow.triangle.2.circlepath" : "envelope.badge")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(Theme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke))
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        switch scope {
                        case .upcoming: Text("Upcoming")
                        case .all:
                            switch categoryFilter {
                            case .invitations: Text("All Invitations")
                            case .bills: Text("Bills & Reminders")
                            case .all: Text("All Events")
                            }
                        case .day:
                            if Calendar.current.isDateInToday(selected) { Text("Today") }
                            else { Text(selected.formatted(.dateTime.weekday(.wide))) }
                        }
                    }.font(.system(size: 22, weight: .bold))
                    Text(agendaSubtitle)
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Picker("View", selection: $scope) {
                    ForEach(AgendaScope.allCases) { item in
                        Text(LocalizedStringKey(item.rawValue)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }
            if !events.isEmpty {
                HStack(spacing: 8) {
                    categoryChip(.all, count: events.count)
                    categoryChip(.invitations, count: invitationCount)
                    categoryChip(.bills, count: billReminderCount)
                    Spacer()
                }
            }
            if visibleEvents.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: 26, weight: .light)).foregroundStyle(Theme.accent)
                    Text(LocalizedStringKey(emptyTitle))
                        .font(.system(size: 14, weight: .semibold))
                    Text(LocalizedStringKey(emptyDescription))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                    if scope == .day, !upcomingEvents.isEmpty {
                        Button("Show Upcoming (\(upcomingEvents.count))") { scope = .upcoming }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    } else if scope == .upcoming, !filteredByCategory.isEmpty {
                        Button("Show All (\(filteredByCategory.count))") { scope = .all }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    } else if categoryFilter != .all, !events.isEmpty {
                        Button("Show All Events (\(events.count))") { categoryFilter = .all; scope = .all }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 48).padding(.horizontal, 20)
                .background(Theme.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke))
            } else if scope == .day {
                LazyVStack(spacing: 10) {
                    ForEach(selectedDayEvents) { event in eventRow(event) }
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(groupedVisibleEvents, id: \.day) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(daySectionTitle(group.day))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                                .padding(.leading, 2)
                            ForEach(group.items) { event in eventRow(event) }
                        }
                    }
                }
            }
            Text("Calendar scans .ics attachments and calendar invites in your mail. Bill reminders attached as .ics files are labeled separately from meeting invitations.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(minWidth: 340, maxWidth: .infinity, alignment: .topLeading)
    }

    private func categoryChip(_ item: CategoryFilter, count: Int) -> some View {
        let selected = categoryFilter == item
        return Button {
            categoryFilter = item
        } label: {
            HStack(spacing: 5) {
                Text(LocalizedStringKey(item.rawValue))
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(selected ? Theme.accent : Theme.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background((selected ? Theme.accent.opacity(0.14) : Theme.canvas.opacity(0.7)), in: Capsule())
            }
            .foregroundStyle(selected ? Theme.accent : Color.primary.opacity(0.78))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background((selected ? Theme.accent.opacity(0.10) : Theme.surface.opacity(0.7)), in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Theme.accent.opacity(0.35) : Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var agendaSubtitle: String {
        switch scope {
        case .upcoming:
            return "\(upcomingEvents.count) upcoming · \(invitationCount) invitations · \(billReminderCount) reminders"
        case .all:
            let total = filteredByCategory.count
            switch categoryFilter {
            case .invitations: return "\(total) \(total == 1 ? "invitation" : "invitations") found in mail"
            case .bills: return "\(total) \(total == 1 ? "reminder" : "reminders") found in mail"
            case .all: return "\(total) \(total == 1 ? "event" : "events") found in mail"
            }
        case .day:
            return "\(selected.formatted(.dateTime.month(.wide).day().year())) · \(selectedDayEvents.count) \(selectedDayEvents.count == 1 ? "event" : "events")"
        }
    }

    private var emptyTitle: String {
        if loading { return "Looking for calendar events" }
        if categoryFilter == .invitations { return "No meeting invitations" }
        switch scope {
        case .upcoming: return "No upcoming events"
        case .day: return "No events for this day"
        case .all: return "No calendar events found"
        }
    }

    private var emptyDescription: String {
        if categoryFilter == .invitations && billReminderCount > 0 {
            return "Only \(billReminderCount) bill or calendar \(billReminderCount == 1 ? "reminder was" : "reminders were") found in mail."
        }
        switch scope {
        case .upcoming: return filteredByCategory.isEmpty ? "Calendar events come from .ics invites and reminders found in your mail." : "You have \(filteredByCategory.count) past events in mail."
        case .day: return "Pick another date or switch to Upcoming to see your schedule."
        case .all: return "Calendar events come from .ics invites and reminders found in your mail."
        }
    }

    private func daySectionTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today · \(day.formatted(.dateTime.month(.wide).day()))" }
        if cal.isDateInTomorrow(day) { return "Tomorrow · \(day.formatted(.dateTime.month(.wide).day()))" }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    private func kindAccent(_ kind: MailCalendarEvent.Kind) -> Color {
        switch kind {
        case .invitation: return Theme.accent
        case .billReminder: return Theme.warning
        case .event: return Color(red: 0.16, green: 0.62, blue: 0.65)
        }
    }

    private func eventRow(_ event: MailCalendarEvent) -> some View {
        let currentStatus = rsvpOverrides[event.id] ?? event.myStatus(ownAddresses: ownAddresses)
        let accent = kindAccent(event.kind)
        return HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(accent).frame(width: 4).frame(minHeight: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.allDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                if let end = event.end, !event.allDay {
                    Text("until \(end.formatted(date: .omitted, time: .shortened))").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }.frame(width: 88, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(event.title).font(.system(size: 14, weight: .semibold)).textSelection(.enabled)
                    if event.kind != .invitation {
                        Text(LocalizedStringKey(event.kind.label))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: Capsule())
                    }
                    if let currentStatus {
                        Text(currentStatus.badgeLabel)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(statusColor(currentStatus))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(statusColor(currentStatus).opacity(0.14), in: Capsule())
                    }
                }
                Text([event.location, event.organizerDisplay, event.recurring ? "Recurring" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button {
                addingEvents.insert(event.id)
                Task {
                    defer { addingEvents.remove(event.id) }
                    do {
                        try await CalendarIntegration.shared.add(event)
                        addedEvents.insert(event.id)
                        model.showActionNotice("Added to Calendar")
                    } catch { model.actionError = error.localizedDescription }
                }
            } label: {
                Image(systemName: addedEvents.contains(event.id) ? "calendar.badge.checkmark" : "calendar.badge.plus")
                    .font(.system(size: 13)).padding(8)
            }
            .buttonStyle(ReaderToolButtonStyle())
            .disabled(addingEvents.contains(event.id) || addedEvents.contains(event.id))
            .help(event.recurring ? "Add this occurrence to Calendar" : "Add to Calendar")
            .accessibilityLabel(event.recurring ? "Add this occurrence to Calendar" : "Add to Calendar")
            if event.kind == .invitation && model.canRespondToInvitation(event) {
                Menu {
                    Button("Accept") { respond(event, status: .accepted) }
                    Button("Maybe") { respond(event, status: .tentative) }
                    Button("Decline", role: .destructive) { respond(event, status: .declined) }
                } label: {
                    Label(currentStatus?.badgeLabel ?? "RSVP", systemImage: "checkmark.circle").font(.system(size: 12, weight: .medium)).padding(8)
                }
                .menuStyle(.borderlessButton)
                .disabled(respondingEvents.contains(event.id))
                .help("Reply to the organizer")
            }
            Button { model.openCalendarMessage(event.message) } label: {
                Image(systemName: "envelope.open").font(.system(size: 12, weight: .medium)).padding(8)
            }.buttonStyle(.borderless).background(Theme.selected, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).help("Open email").accessibilityLabel("Open email")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke))
    }

    private func statusColor(_ status: CalendarReplyStatus) -> Color {
        switch status {
        case .accepted: return Color(red: 0.20, green: 0.65, blue: 0.42)
        case .tentative: return Theme.warning
        case .declined: return Color.red
        }
    }

    private func respond(_ event: MailCalendarEvent, status: CalendarReplyStatus) {
        respondingEvents.insert(event.id)
        Task {
            defer { respondingEvents.remove(event.id) }
            do {
                try await model.respondToInvitation(event, status: status)
                rsvpOverrides[event.id] = status
            } catch { model.actionError = "Could not send RSVP: \(error.localizedDescription)" }
        }
    }

    private func refresh() {
        scanTask?.cancel()
        let token = UUID(); generation = token; loading = true; status = "Checking downloaded invitations…"
        let snapshot = model.calendarMessageSnapshot()
        scanTask = Task {
            let cached = (try? await AppModel.background { MailCalendarIndex.events(in: snapshot) }) ?? []
            guard generation == token, !Task.isCancelled else { return }
            events = cached; status = "Searching mail for invitations…"
            let fetched = await model.fetchCalendarEvents { message in
                if generation == token { status = message }
            }
            guard generation == token, !Task.isCancelled else { return }
            events = fetched.events; loading = false; status = fetched.status
            if pendingNewMail { pendingNewMail = false; refresh() }
        }
    }
}
