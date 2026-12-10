import AppKit
import EventKit
import Foundation
import Vision

/// Extracts searchable text from attachments beyond PDF: CSV/TSV, DOCX, XLSX, ZIP listing, plain text, and Image OCR (Vision).
enum RichAttachmentExtractor {
    static func withTemporaryArchive<T>(data: Data, _ body: (URL) -> T) -> T? {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-attachment-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = directory.appendingPathComponent("attachment.zip")
        do {
            try PrivateFileStore.writeAtomically(data, to: archive)
            return body(archive)
        } catch { return nil }
    }
    static func extractText(data: Data, filename: String, mimeType: String = "") async -> String? {
        let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
        let mime = mimeType.lowercased()

        // 1. CSV / TSV
        if ext == "csv" || ext == "tsv" || mime.contains("csv") {
            return summarizeCSV(data: data, delimiter: ext == "tsv" ? "\t" : ",")
        }

        // 2. Plain text / JSON / Markdown / Logs / ICS
        if ["txt", "md", "markdown", "json", "log", "xml", "ics", "yaml", "yml"].contains(ext) || mime.hasPrefix("text/") {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : String(text.prefix(16_000))
        }

        // 3. DOCX
        if ext == "docx" || mime.contains("wordprocessingml") {
            return await extractZipXMLText(data: data, entryPath: "word/document.xml")
        }

        // 4. XLSX
        if ext == "xlsx" || mime.contains("spreadsheetml") {
            return await extractXLSXSummary(data: data)
        }

        // 5. ZIP listing (safe metadata listing only, never extracts files to workspace)
        if ext == "zip" || mime.contains("zip") {
            return await listZipEntries(data: data)
        }

        // 6. Images -> Vision on-device OCR
        if ["png", "jpg", "jpeg", "heic", "tiff", "tif", "webp", "bmp"].contains(ext) || mime.hasPrefix("image/") {
            return await recognizeImageText(data: data)
        }

        return nil
    }

    static func summarizeCSV(data: Data, delimiter: Character = ",") -> String? {
        let raw = String(decoding: data, as: UTF8.self)
        let lines = raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return nil }
        let headers = lines[0].split(separator: delimiter).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let previewRows = lines.prefix(40).joined(separator: "\n")
        return "CSV summary: \(lines.count) rows, \(headers.count) columns (\(headers.joined(separator: ", "))).\n\n\(String(previewRows.prefix(12_000)))"
    }

    static func listZipEntries(data: Data) async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let out = withTemporaryArchive(data: data) { runUnzip(args: ["-Z1", $0.path]) } ?? nil
                guard let out, !out.isEmpty else { cont.resume(returning: nil); return }
                let entries = out.components(separatedBy: .newlines).filter { !$0.isEmpty }
                cont.resume(returning: "ZIP archive (\(entries.count) entries):\n" + entries.prefix(100).joined(separator: "\n"))
            }
        }
    }

    private static func extractZipXMLText(data: Data, entryPath: String) async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                guard let xml = withTemporaryArchive(data: data, { runUnzip(args: ["-p", $0.path, entryPath]) }) ?? nil, !xml.isEmpty else {
                    cont.resume(returning: nil); return
                }
                let stripped = stripXMLTags(xml)
                cont.resume(returning: stripped.isEmpty ? nil : String(stripped.prefix(16_000)))
            }
        }
    }

    private static func extractXLSXSummary(data: Data) async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let result = withTemporaryArchive(data: data) { tmp -> String in
                let entries = (runUnzip(args: ["-Z1", tmp.path]) ?? "").components(separatedBy: .newlines)
                let sheets = entries.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }
                var parts: [String] = ["XLSX workbook (\(sheets.count) sheet(s)): \(sheets.joined(separator: ", "))"]
                if let shared = runUnzip(args: ["-p", tmp.path, "xl/sharedStrings.xml"]) {
                    let strings = stripXMLTags(shared)
                    if !strings.isEmpty { parts.append("Extracted cell text:\n" + String(strings.prefix(10_000))) }
                }
                return parts.joined(separator: "\n\n")
                }
                cont.resume(returning: result)
            }
        }
    }

    private static func recognizeImageText(data: Data) async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                guard let nsImg = NSImage(data: data),
                      let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    cont.resume(returning: nil); return
                }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cgImg, options: [:])
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    cont.resume(returning: joined.isEmpty ? nil : "OCR text from image:\n" + String(joined.prefix(12_000)))
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    static func runUnzip(args: [String], maxBytes: Int = 2 * 1024 * 1024, timeoutSeconds: TimeInterval = 5, executable: URL = URL(fileURLWithPath: "/usr/bin/unzip")) -> String? {
        let p = Process()
        p.executableURL = executable
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        // Diagnostics are not used here. An unread pipe can fill and block unzip.
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: killer)
            let handle = pipe.fileHandleForReading
            var collected = Data()
            collected.reserveCapacity(min(65_536, maxBytes))
            while collected.count < maxBytes {
                let remaining = maxBytes - collected.count
                let chunk = (try? handle.read(upToCount: min(65_536, remaining))) ?? Data()
                if chunk.isEmpty { break }
                collected.append(chunk)
            }
            if collected.count >= maxBytes, p.isRunning { p.terminate() }
            p.waitUntilExit()
            killer.cancel()
            guard !collected.isEmpty, (p.terminationStatus == 0 || collected.count >= maxBytes) else { return nil }
            return String(decoding: collected, as: UTF8.self)
        } catch {
            return nil
        }
    }

    private static func stripXMLTags(_ xml: String) -> String {
        var out = ""
        out.reserveCapacity(xml.count / 2)
        var inTag = false
        for ch in xml {
            if ch == "<" { inTag = true; out.append(" "); continue }
            if ch == ">" { inTag = false; continue }
            if !inTag { out.append(ch) }
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// EventKit integration for real macOS calendars: read-only listing, free/busy helper, and approval-gated event creation.
enum CalendarKitBridge {
    private static let store = EKEventStore()

    private static func requestCalendarAccess() async -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            if status == .fullAccess { return true }
            if status == .denied || status == .restricted { return false }
            return (try? await store.requestFullAccessToEvents()) ?? false
        } else {
            if status == .authorized { return true }
            if status == .denied || status == .restricted { return false }
            return await withCheckedContinuation { cont in
                store.requestAccess(to: .event) { ok, _ in cont.resume(returning: ok) }
            }
        }
    }

    static func listEvents(daysAhead: Int = 14) async -> ToolOutcome {
        guard await requestCalendarAccess() else {
            return .refused("Apple Calendar access is not granted. Enable Calendars access for AckMail in System Settings → Privacy & Security → Calendars.")
        }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let start = Calendar.current.startOfDay(for: Date())
                let end = start.addingTimeInterval(Double(max(1, min(60, daysAhead))) * 86_400)
                let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
                let events = store.events(matching: predicate).sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
                if events.isEmpty {
                    cont.resume(returning: .success("No Apple Calendar events found in the next \(daysAhead) days."))
                    return
                }
                let lines = events.prefix(40).map { ev -> String in
                    let when = ev.startDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Time unavailable"
                    let end = ev.endDate.map { " – " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
                    let loc = ev.location.flatMap { $0.isEmpty ? nil : " @ " + $0 } ?? ""
                    return "• \(when)\(end): \(ev.title ?? "(Untitled)")\(loc) [\(ev.calendar?.title ?? "Calendar unavailable")]"
                }
                cont.resume(returning: .success("Apple Calendar events (next \(daysAhead) days):\n" + lines.joined(separator: "\n")))
            }
        }
    }

    static func freeBusySummary(on date: Date = Date()) async -> ToolOutcome {
        guard await requestCalendarAccess() else { return .refused("Apple Calendar access is not granted.") }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let start = Calendar.current.startOfDay(for: date)
                let end = start.addingTimeInterval(86_400)
                let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
                let busy = store.events(matching: predicate).filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }
                if busy.isEmpty {
                    cont.resume(returning: .success("Calendar is completely open on \(date.formatted(date: .abbreviated, time: .omitted))."))
                    return
                }
                let slots = busy.map { "\($0.startDate.formatted(date: .omitted, time: .shortened))–\($0.endDate.formatted(date: .omitted, time: .shortened))" }.joined(separator: ", ")
                cont.resume(returning: .success("Busy on \(date.formatted(date: .abbreviated, time: .omitted)): \(slots)."))
            }
        }
    }


    /// Must ONLY be called after native single-use AssistantActionApproval!
    static func createEvent(title: String, start: Date, end: Date, location: String?, notes: String?) async throws -> String {
        guard await requestCalendarAccess() else {
            throw MailError("Apple Calendar access is not granted. Enable it in System Settings → Privacy & Security → Calendars.")
        }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                guard let defaultCalendar = store.defaultCalendarForNewEvents else {
                    cont.resume(throwing: MailError("Choose a default calendar in Apple Calendar before creating events."))
                    return
                }
                let event = EKEvent(eventStore: store)
                event.title = title
                event.startDate = start
                event.endDate = end > start ? end : start.addingTimeInterval(3600)
                event.location = location
                event.notes = notes
                event.calendar = defaultCalendar
                do {
                    try store.save(event, span: .thisEvent, commit: true)
                    cont.resume(returning: "Created calendar event “\(title)” on \(start.formatted(date: .abbreviated, time: .shortened)).")
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }
}

enum AttachmentsAndCalendarTests {
    static func selfTest() throws {
        let csv = Data("Item,Amount,Status\nHosting,128.00,Paid\nDomain,14.00,Due\n".utf8)
        guard let summary = RichAttachmentExtractor.summarizeCSV(data: csv),
              summary.contains("3 rows"), summary.contains("Hosting") else {
            throw MailError("CSV summarization failed")
        }
        let output = RichAttachmentExtractor.runUnzip(args: ["-c", "head -c 1048576 /dev/zero >&2; printf done"], timeoutSeconds: 3, executable: URL(fileURLWithPath: "/bin/sh"))
        guard output == "done" else { throw MailError("Attachment subprocess blocked on diagnostics") }
        var temporaryArchive: URL?
        let privateArchive = RichAttachmentExtractor.withTemporaryArchive(data: Data("test".utf8)) { url -> Bool in
            temporaryArchive = url
            let file = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
            let directory = (try? FileManager.default.attributesOfItem(atPath: url.deletingLastPathComponent().path)[.posixPermissions] as? NSNumber)?.intValue
            return file == 0o600 && directory == 0o700
        }
        guard privateArchive == true, let temporaryArchive, !FileManager.default.fileExists(atPath: temporaryArchive.deletingLastPathComponent().path) else {
            throw MailError("Attachment temporary archive permissions or cleanup failed")
        }
        let zip = Data(base64Encoded: "UEsDBBQAAAAAAABJg11E+67SDAAAAAwAAAARAAAAd29yZC9kb2N1bWVudC54bWw8cD5oZWxsbzwvcD5QSwECFAMUAAAAAAAASYNdRPuu0gwAAAAMAAAAEQAAAAAAAAAAAAAAgAEAAAAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAEAAQA/AAAAOwAAAAAA")!
        let extracted = RichAttachmentExtractor.withTemporaryArchive(data: zip) { RichAttachmentExtractor.runUnzip(args: ["-p", $0.path, "word/document.xml"]) } ?? nil
        guard extracted == "<p>hello</p>" else { throw MailError("Private attachment extraction failed") }
        guard AutonomyPolicy.policy(for: "create_calendar_event", args: [:], mode: .autoWithUndo) == .confirm else {
            throw MailError("create_calendar_event must ALWAYS require confirm!")
        }
        print("Phase 6 RichAttachmentExtractor & CalendarKitBridge OK")
    }
}
