import SwiftUI

struct MailCalendarEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date?
    let allDay: Bool
    let location: String
    let message: MailMessage
    let recurring: Bool
    let uid: String
    let recurrenceIDLine: String?
    let organizerLine: String?
    let attendeeLines: [String]
}

enum CalendarReplyStatus {
    case accepted, tentative, declined
    var iCalendarValue: String {
        switch self { case .accepted: return "ACCEPTED"; case .tentative: return "TENTATIVE"; case .declined: return "DECLINED" }
    }
    var subjectPrefix: String {
        switch self { case .accepted: return "Accepted"; case .tentative: return "Tentative"; case .declined: return "Declined" }
    }
    var message: String {
        switch self { case .accepted: return "I’ve accepted this invitation."; case .tentative: return "I may attend this invitation."; case .declined: return "I can’t attend this invitation." }
    }
}

enum MailCalendarIndex {
    static func events(in messages: [MailMessage], suppliedBodies: [String: Data] = [:]) -> [MailCalendarEvent] {
        var events: [String: MailCalendarEvent] = [:]
        var versions: [String: (sequence: Int, stamp: Date)] = [:]
        for message in messages.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
            let supplied = suppliedBodies[message.id]
            guard supplied != nil || OfflineBodyStore.cachedKeys(accountID: message.accountID).contains(OfflineBodyStore.cacheKey(for: message.id, accountID: message.accountID)) else { continue }
            guard let raw = supplied ?? OfflineBodyStore.read(message.id, accountID: message.accountID), OfflineBodyStore.matches(raw, expectedMessageID: message.messageID) else { continue }
            let parsed = MIME.parse(raw)
            let files = parsed.calendars + parsed.attachments.filter { $0.name.lowercased().hasSuffix(".ics") }.map(\.data)
            for data in files {
                let text = MIME.str(data).replacingOccurrences(of: "\r\n ", with: "").replacingOccurrences(of: "\r\n\t", with: "")
                let cancelledMessage = text.uppercased().contains("METHOD:CANCEL")
                for component in text.components(separatedBy: "BEGIN:VEVENT").dropFirst() {
                    let body = component.components(separatedBy: "END:VEVENT").first ?? ""
                    var fields: [String: (String, String)] = [:]
                    // iCalendar uses CRLF; normalize before splitting
                    for line in body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") {
                        guard let colon = line.firstIndex(of: ":") else { continue }
                        let head = String(line[..<colon]); let key = head.components(separatedBy: ";").first?.uppercased() ?? ""
                        if fields[key] == nil { fields[key] = (head, String(line[line.index(after: colon)...])) }
                    }
                    let uid = fields["UID"]?.1 ?? message.id
                    let instance = fields["RECURRENCE-ID"]?.1 ?? "master"
                    let id = "\(message.accountID.uuidString)|\(uid)|\(instance)"
                    let sequence = Int(fields["SEQUENCE"]?.1 ?? "0") ?? 0
                    let stamp = fields["DTSTAMP"].flatMap(date) ?? message.date ?? .distantPast
                    if let previous = versions[id], previous.sequence > sequence || (previous.sequence == sequence && previous.stamp >= stamp) { continue }
                    if cancelledMessage || fields["STATUS"]?.1.uppercased() == "CANCELLED" {
                        versions[id] = (sequence, stamp); events[id] = nil; continue
                    }
                    guard let startField = fields["DTSTART"], let start = date(startField) else { continue }
                    versions[id] = (sequence, stamp)
                    let title = unescape(fields["SUMMARY"]?.1 ?? message.subject)
                    events[id] = MailCalendarEvent(id: id, title: title, start: start,
                        end: fields["DTEND"].flatMap(date), allDay: startField.0.uppercased().contains("VALUE=DATE") || startField.1.count == 8,
                        location: fields["LOCATION"].map { unescape($0.1) } ?? "",
                        message: message, recurring: fields["RRULE"] != nil,
                        uid: uid, recurrenceIDLine: fields["RECURRENCE-ID"].map { "\($0.0):\($0.1)" },
                        organizerLine: fields["ORGANIZER"].map { "\($0.0):\($0.1)" },
                        attendeeLines: body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                            .components(separatedBy: "\n").filter { $0.uppercased().hasPrefix("ATTENDEE") && $0.contains(":") })
                }
            }
        }
        return events.values.sorted { $0.start < $1.start }
    }

    private static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static let dateFormatterCache: NSCache<NSString, DateFormatter> = {
        let c = NSCache<NSString, DateFormatter>(); c.countLimit = 20; return c
    }()

    private static func date(_ field: (String, String)) -> Date? {
        let value = field.1.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let tz = field.0.components(separatedBy: ";").first(where: { $0.uppercased().hasPrefix("TZID=") }).map {
            String($0.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        if let tz, TimeZone(identifier: tz) == nil { return nil }
        let resolvedTZ = value.hasSuffix("Z") ? TimeZone(secondsFromGMT: 0) : (tz.flatMap(TimeZone.init(identifier:)) ?? .current)
        let format = value.count == 8 ? "yyyyMMdd" : (value.hasSuffix("Z") ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd'T'HHmmss")
        let cacheKey = "\(format)|\(resolvedTZ?.identifier ?? "local")" as NSString
        let f: DateFormatter
        if let cached = dateFormatterCache.object(forKey: cacheKey) {
            f = cached
        } else {
            f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.isLenient = false
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = resolvedTZ
            f.dateFormat = format
            dateFormatterCache.setObject(f, forKey: cacheKey)
        }
        return f.date(from: value)
    }
}

struct MailCalendarView: View {
    @ObservedObject var model: AppModel
    @State private var selected = Date()
    @State private var events: [MailCalendarEvent] = []
    @State private var loading = false
    @State private var status = "Checking downloaded invitations"
    @State private var generation = UUID()
    @State private var scanTask: Task<Void, Never>?
    @State private var pendingNewMail = false
    private var selectedEvents: [MailCalendarEvent] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: selected)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        return events.filter { event in
            if let eventEnd = event.end, eventEnd > event.start { return event.start < end && eventEnd > start }
            return event.start >= start && event.start < end
        }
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
                .frame(width: 44, height: 44).background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 3) {
                Text("Calendar").font(.system(size: 23, weight: .bold))
                Text("Invitations from your mail").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            if loading { ProgressView().controlSize(.small).help("Searching for invitations") }
            Button(action: refresh) { Label("Refresh", systemImage: "arrow.clockwise") }
                .buttonStyle(.bordered).disabled(loading).help("Search mail for invitations")
        }.padding(.horizontal, 28).padding(.vertical, 20)
    }

    private var datePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("YOUR SCHEDULE").font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Today") { selected = Date() }.buttonStyle(.borderless).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            DatePicker("Date", selection: $selected, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
            Divider().overlay(Theme.hairline)
            Label(status, systemImage: loading ? "arrow.triangle.2.circlepath" : "envelope.badge")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(Theme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.stroke))
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        if Calendar.current.isDateInToday(selected) { Text("Today") }
                        else { Text(selected.formatted(.dateTime.weekday(.wide))) }
                    }.font(.system(size: 22, weight: .bold))
                    Text(selected.formatted(.dateTime.month(.wide).day().year()))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text("\(selectedEvents.count) \(selectedEvents.count == 1 ? "event" : "events")")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(Theme.surface, in: Capsule())
            }
            if selectedEvents.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: 26, weight: .light)).foregroundStyle(Theme.accent)
                    Text(LocalizedStringKey(loading ? "Looking for invitations" : "No invitations for this day"))
                        .font(.system(size: 14, weight: .semibold))
                    Text("Calendar events come from invitations found in your mail.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 48).padding(.horizontal, 20)
                .background(Theme.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.stroke))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(selectedEvents) { event in eventRow(event) }
                }
            }
            Text("Search covers likely invitations in mail. Some events may be missing; recurring invitations show their first occurrence.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(minWidth: 340, maxWidth: .infinity, alignment: .topLeading)
    }

    private func eventRow(_ event: MailCalendarEvent) -> some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 4).frame(minHeight: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.allDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                if let end = event.end, !event.allDay {
                    Text("until \(end.formatted(date: .omitted, time: .shortened))").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }.frame(width: 88, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                Text(event.title).font(.system(size: 14, weight: .semibold)).textSelection(.enabled)
                Text([event.location, event.message.sender, event.recurring ? "Recurring · first occurrence" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if model.canRespondToInvitation(event) {
                Menu {
                    Button("Accept") { respond(event, status: .accepted) }
                    Button("Maybe") { respond(event, status: .tentative) }
                    Button("Decline", role: .destructive) { respond(event, status: .declined) }
                } label: {
                    Label("RSVP", systemImage: "checkmark.circle").font(.system(size: 12, weight: .medium)).padding(8)
                }
                .menuStyle(.borderlessButton)
                .help("Reply to the organizer")
            }
            Button { model.openCalendarMessage(event.message) } label: {
                Image(systemName: "envelope.open").font(.system(size: 12, weight: .medium)).padding(8)
            }.buttonStyle(.borderless).background(Theme.selected, in: RoundedRectangle(cornerRadius: 9)).help("Open invitation email")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.stroke))
    }

    private func respond(_ event: MailCalendarEvent, status: CalendarReplyStatus) {
        Task {
            do { try await model.respondToInvitation(event, status: status) }
            catch { model.actionError = "Could not send RSVP: \(error.localizedDescription)" }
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
            let discovery = await model.discoverCalendarMail { completed, total in
                if generation == token { status = "Searching folders \(completed) of \(total)…" }
            }
            guard generation == token, !Task.isCancelled else { return }
            let candidates = Array(discovery.messages.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.prefix(100))
            var bodies: [String: Data] = [:]
            var failures = discovery.errors.count
            await withTaskGroup(of: (String, Data?).self) { group in
                func submit(_ index: Int) {
                    let message = candidates[index]
                    group.addTask {
                        do { return (message.id, try await model.downloadCalendarCandidate(message)) }
                        catch { return (message.id, nil) }
                    }
                }
                var next = 0, completed = 0
                while next < min(3, candidates.count) { submit(next); next += 1 }
                while let (id, raw) = await group.next() {
                    if let raw { bodies[id] = raw } else { failures += 1 }
                    completed += 1
                    if generation == token { status = "Checking invitations \(completed) of \(candidates.count)…" }
                    if Task.isCancelled { group.cancelAll(); break }
                    if next < candidates.count { submit(next); next += 1 }
                }
            }
            guard generation == token, !Task.isCancelled else { return }
            let unique = Dictionary((snapshot + candidates).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            let combined = Array(unique.values)
            let loadedBodies = bodies
            let found = (try? await AppModel.background { MailCalendarIndex.events(in: combined, suppliedBodies: loadedBodies) }) ?? cached
            guard generation == token, !Task.isCancelled else { return }
            events = found; loading = false
            let limited = discovery.limited || discovery.messages.count > candidates.count
            status = failures > 0 ? "Search incomplete · \(failures) folder or message errors" : (limited ? "Recent invitations checked · search limited" : "Likely invitations checked")
            if pendingNewMail { pendingNewMail = false; refresh() }
        }
    }
}
