import Foundation

/// Builds IMAP search keys without interpolating unescaped user input into commands.
enum SearchQuery {
    /// Only plain terms can be answered safely from cached headers and previews.
    static func localTerms(_ input: String) -> [String]? {
        let terms = input.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !terms.isEmpty, terms.allSatisfy({ !$0.contains(":") && !$0.contains("\"") }) else { return nil }
        return terms
    }

    static func matchesCached(_ message: MailMessage, terms: [String]) -> Bool {
        let fields = [message.sender, message.fromAddr, message.toAddresses ?? "", message.subject, message.preview]
        return terms.allSatisfy { term in fields.contains { $0.localizedCaseInsensitiveContains(term) } }
    }
    static func requiresAttachment(_ input: String) -> Bool {
        input.split(whereSeparator: { $0.isWhitespace }).contains { $0.lowercased() == "has:attachment" }
    }

    /// Gmail can filter attachment-bearing messages on the server for read-only previews.
    static func serverCriteria(_ criteria: String, gmailAttachmentPreview: Bool) -> String {
        gmailAttachmentPreview ? "\(criteria) X-GM-RAW \(IMAPSession.q("has:attachment"))" : criteria
    }

    private static let tokenRegex = try? NSRegularExpression(pattern: #"(?:[^\s\"]+|\"[^\"]*\")+"#)
    private static let dateLock = NSLock()
    private static let ymdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()
    private static let imapDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "d-MMM-yyyy"
        return f
    }()

    static func criteria(_ input: String, includeBodies: Bool = true) throws -> String {
        guard input.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { throw MailError("Search cannot contain control characters.") }
        guard let re = tokenRegex else { throw MailError("Search parser unavailable.") }
        let tokens = re.matches(in: input, range: NSRange(input.startIndex..., in: input)).compactMap { match -> String? in
            guard let range = Range(match.range, in: input) else { return nil }
            return String(input[range]).replacingOccurrences(of: "\"", with: "")
        }
        var parts: [String] = []
        for token in tokens {
            let components = token.split(separator: ":", maxSplits: 1).map(String.init)
            let key = components.count == 2 ? components[0].lowercased() : ""
            let value = components.count == 2 ? components[1] : token
            guard !value.isEmpty else { throw MailError("A search filter needs a value.") }
            switch key {
            case "from": parts.append("FROM \(IMAPSession.q(value))")
            case "to": parts.append("TO \(IMAPSession.q(value))")
            case "subject": parts.append("SUBJECT \(IMAPSession.q(value))")
            case "body":
                guard includeBodies else { throw MailError("Body search is turned off in Settings → AI Assistant.") }
                parts.append("BODY \(IMAPSession.q(value))")
            case "after", "before":
                dateLock.lock()
                let parsed = ymdFormatter.date(from: value)
                let roundTripped = parsed.map { ymdFormatter.string(from: $0) }
                let formatted = parsed.map { imapDateFormatter.string(from: $0) }
                dateLock.unlock()
                guard let formatted, roundTripped == value else { throw MailError("Use dates like 2026-11-08.") }
                parts.append("\(key == "after" ? "SINCE" : "BEFORE") \(formatted)")
            case "has":
                guard value.lowercased() == "attachment" else { throw MailError("The supported has: filter is has:attachment.") }
                guard includeBodies else { throw MailError("Attachment search is turned off in Settings → AI Assistant.") }
            case "category":
                throw MailError("Category filters are only supported for Gmail promotions in the assistant.")
            default:
                let quoted = IMAPSession.q(token)
                parts.append(includeBodies ? "TEXT \(quoted)" : "OR OR FROM \(quoted) SUBJECT \(quoted) TO \(quoted)")
            }
        }
        if parts.isEmpty && requiresAttachment(input) { return "ALL" }
        guard !parts.isEmpty else { throw MailError("Enter a search term.") }
        return parts.joined(separator: " ")
    }
}
