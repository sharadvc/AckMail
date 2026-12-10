import Foundation
import UniformTypeIdentifiers

enum MIME {
    struct Attachment: Identifiable {
        let id = UUID()
        let name: String
        let data: Data
    }
    struct Parsed { var text: String?; var html: String?; var attachments: [Attachment] = []; var calendars: [Data] = [] }

    // MARK: header handling
    static func str(_ d: Data) -> String {
        String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
    }

    static func split(_ d: Data) -> (head: String, body: Data) {
        let b = [UInt8](d)
        var i = 0
        while i < b.count {
            if b[i] == 10 {
                if i + 1 < b.count, b[i + 1] == 10 { return (str(Data(b[0..<i])), Data(b[(i + 2)...])) }
                if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { return (str(Data(b[0..<i])), Data(b[(i + 3)...])) }
            }
            i += 1
        }
        return (str(d), Data())
    }

    static func headers(_ head: String) -> [String: String] {
        var result = [String: String]()
        var key: String?
        var value = ""
        func flush() { if let k = key, result[k] == nil { result[k] = value.trimmingCharacters(in: .whitespacesAndNewlines) } }
        for raw in head.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.first == " " || line.first == "\t" { value += " " + line.trimmingCharacters(in: .whitespaces); continue }
            flush()
            if let c = line.firstIndex(of: ":") {
                key = line[..<c].lowercased()
                value = String(line[line.index(after: c)...])
            } else { key = nil }
        }
        flush()
        return result
    }

    static func replyAllRecipients(headers: [String: String], fallbackFrom: String, fallbackTo: String, ownAddresses: [String]) -> (to: [String], cc: [String]) {
        let own = Set(ownAddresses.map { $0.lowercased() })
        var seen = Set<String>()
        func unique(_ raw: String) -> [String] {
            emailAddresses(raw).filter { address in
                let key = address.lowercased()
                return !own.contains(key) && seen.insert(key).inserted
            }
        }
        let primary = unique(headers["reply-to"] ?? headers["from"] ?? fallbackFrom)
        let others = unique(headers["to"] ?? fallbackTo)
        let cc = unique(headers["cc"] ?? "")
        let to = primary + others
        return to.isEmpty ? (cc, []) : (to, cc)
    }

    static func encoding(_ charset: String?) -> String.Encoding {
        guard let cs = charset?.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")), !cs.isEmpty else { return .utf8 }
        let cf = CFStringConvertIANACharSetNameToEncoding(cs as CFString)
        if cf == kCFStringEncodingInvalidId { return .utf8 }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    /// RFC 2047 encoded-word decoding.
    private static let decodeWordsSpaceRe = try? NSRegularExpression(pattern: #"(\?=)\s+(=\?)"#)
    private static let decodeWordsEncodedRe = try? NSRegularExpression(pattern: #"=\?([^?]+)\?([bBqQ])\?([^?]*)\?="#)

    static func decodeWords(_ s: String) -> String {
        guard s.contains("=?") else { return s }
        var input = s
        if let re = decodeWordsSpaceRe {
            input = re.stringByReplacingMatches(in: input, range: NSRange(input.startIndex..., in: input), withTemplate: "$1$2")
        }
        guard let re = decodeWordsEncodedRe else { return s }
        var out = ""
        var last = input.startIndex
        for m in re.matches(in: input, range: NSRange(input.startIndex..., in: input)) {
            guard let full = Range(m.range, in: input), let cs = Range(m.range(at: 1), in: input),
                  let en = Range(m.range(at: 2), in: input), let tx = Range(m.range(at: 3), in: input) else { continue }
            out += input[last..<full.lowerBound]
            let charset = String(input[cs].split(separator: "*").first ?? "")
            let text = String(input[tx])
            var data: Data?
            if input[en].lowercased() == "b" {
                var t = text
                while t.count % 4 != 0 { t += "=" }
                data = Data(base64Encoded: t)
            } else {
                data = qpDecode(Data(text.replacingOccurrences(of: "_", with: " ").utf8))
            }
            if let d = data, let decoded = String(data: d, encoding: encoding(charset)) { out += decoded } else { out += input[full] }
            last = full.upperBound
        }
        out += input[last...]
        return out
    }

    static func qpDecode(_ d: Data) -> Data {
        let b = [UInt8](d)
        if let decoded = RustCore.decodeQuotedPrintable(b) { return decoded }
        var out = [UInt8]()
        out.reserveCapacity(b.count)
        func hex(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 65...70: return c - 55
            case 97...102: return c - 87
            default: return nil
            }
        }
        var i = 0
        while i < b.count {
            if b[i] == 61 {
                if i + 1 < b.count, b[i + 1] == 10 { i += 2; continue }
                if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { i += 3; continue }
                if i + 2 < b.count, let h = hex(b[i + 1]), let l = hex(b[i + 2]) { out.append(h << 4 | l); i += 3; continue }
            }
            out.append(b[i]); i += 1
        }
        return Data(out)
    }

    static func parseAddress(_ raw: String) -> (name: String, addr: String) {
        let s = decodeWords(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = s.captures(#"^\s*"?(.*?)"?\s*<([^>]+)>"#) {
            return (m[1].trimmingCharacters(in: CharacterSet(charactersIn: "\" ")), m[2])
        }
        return ("", s.trimmingCharacters(in: CharacterSet(charactersIn: "<>")))
    }

    private static let emailRegex = try? NSRegularExpression(pattern: #"[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?(?:\.[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?)+"#, options: .caseInsensitive)

    static func emailAddresses(_ raw: String) -> [String] {
        guard let regex = emailRegex else { return [] }
        return regex.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).compactMap {
            guard let range = Range($0.range, in: raw) else { return nil }
            return String(raw[range])
        }
    }

    private static let dateFormats = [
        "EEE, d MMM yyyy HH:mm:ss Z",
        "d MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm Z",
        "EEE, d MMM yy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm:ss zzz"
    ]
    private static let dateFormattersLock = NSLock()
    private static let dateFormatters: [DateFormatter] = {
        let loc = Locale(identifier: "en_US_POSIX")
        return dateFormats.map { fmt in
            let f = DateFormatter()
            f.locale = loc
            f.dateFormat = fmt
            return f
        }
    }()

    static func parseDate(_ raw: String?) -> Date? {
        guard var s = raw else { return nil }
        if let r = s.range(of: #"\s*\(.*\)\s*$"#, options: .regularExpression) { s.removeSubrange(r) }
        dateFormattersLock.lock()
        defer { dateFormattersLock.unlock() }
        for f in dateFormatters {
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    // MARK: structure
    static func contentType(_ value: String?) -> (type: String, params: [String: String]) {
        let parts = (value ?? "text/plain").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        var params = [String: String]()
        for p in parts.dropFirst() {
            guard let eq = p.firstIndex(of: "=") else { continue }
            params[p[..<eq].lowercased()] = String(p[p.index(after: eq)...]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return ((parts.first ?? "text/plain").lowercased(), params)
    }

    static func decodeTransfer(_ body: Data, _ enc: String?) -> Data {
        switch (enc ?? "").lowercased() {
        case "base64": return Data(base64Encoded: body, options: .ignoreUnknownCharacters) ?? body
        case "quoted-printable": return qpDecode(body)
        default: return body
        }
    }

    static func multipartParts(_ body: Data, boundary: String) -> [Data] {
        let delim = Array("--\(boundary)".utf8)
        let b = [UInt8](body)
        var starts = [Int]()
        var i = 0
        while i + delim.count <= b.count {
            if (i == 0 || b[i - 1] == 10) && b[i..<(i + delim.count)].elementsEqual(delim) { starts.append(i); i += delim.count } else { i += 1 }
        }
        var parts = [Data]()
        for (k, s) in starts.enumerated() {
            let after = s + delim.count
            if after + 1 < b.count, b[after] == 45, b[after + 1] == 45 { break }
            var ps = after
            while ps < b.count, b[ps] != 10 { ps += 1 }
            ps += 1
            var pe = k + 1 < starts.count ? starts[k + 1] : b.count
            if pe > 0, pe <= b.count, pe - 1 >= ps, b[pe - 1] == 10 { pe -= 1 }
            if pe > 0, pe - 1 >= ps, b[pe - 1] == 13 { pe -= 1 }
            if ps < pe { parts.append(Data(b[ps..<pe])) }
        }
        return parts
    }

    static func parse(_ data: Data) -> Parsed {
        var p = Parsed()
        walk(data, &p, depth: 0)
        return p
    }

    private static func walk(_ data: Data, _ p: inout Parsed, depth: Int) {
        guard depth < 8 else { return }
        let (head, body) = split(data)
        let h = headers(head)
        let ct = contentType(h["content-type"])
        if ct.type.hasPrefix("multipart/"), let boundary = ct.params["boundary"] {
            for part in multipartParts(body, boundary: boundary) { walk(part, &p, depth: depth + 1) }
            return
        }
        if ct.type == "text/calendar" || ct.type == "application/ics" || ct.type == "text/x-vcalendar" {
            p.calendars.append(decodeTransfer(body, h["content-transfer-encoding"]))
            return
        }
        let disp = h["content-disposition"] ?? ""
        let disposition = contentType(disp).params
        let extendedName = disposition["filename*"].flatMap { value in
            value.components(separatedBy: "''").last?.removingPercentEncoding
        }
        let filename = extendedName ?? disposition["filename"] ?? ct.params["name"]
        if disp.lowercased().hasPrefix("attachment") || filename != nil {
            p.attachments.append(Attachment(name: decodeWords(filename ?? "attachment"),
                                            data: decodeTransfer(body, h["content-transfer-encoding"])))
            return
        }
        guard ct.type == "text/plain" || ct.type == "text/html" else { return }
        let decoded = decodeTransfer(body, h["content-transfer-encoding"])
        let text = String(data: decoded, encoding: encoding(ct.params["charset"])) ?? str(decoded)
        if ct.type == "text/plain", p.text == nil { p.text = text }
        if ct.type == "text/html", p.html == nil { p.html = text }
    }

    // MARK: building
    static func encodeWord(_ s: String) -> String {
        if s.allSatisfy({ $0.isASCII }) { return s }
        return "=?UTF-8?B?" + Data(s.utf8).base64EncodedString() + "?="
    }

    /// Remove header control characters before interpolating any value into RFC 5322 headers.
    private static func safeHeaderValue(_ value: String) -> String {
        value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map { String($0) }.joined()
    }

    private static let rfc5322FormatterLock = NSLock()
    private static let rfc5322LocalFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return df
    }()
    private static let rfc5322UTCFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return df
    }()

    private static func formatRFC5322Date(_ date: Date, utc: Bool = false) -> String {
        rfc5322FormatterLock.lock()
        defer { rfc5322FormatterLock.unlock() }
        return (utc ? rfc5322UTCFormatter : rfc5322LocalFormatter).string(from: date)
    }

    static func build(from: String, to: [String], cc: [String], subject: String, body: String, inReplyTo: String?, replyTo: String? = nil, requestReadReceipt: Bool = false, attachments: [OutgoingAttachment] = [], html: String? = nil) -> Data {
        let safeFrom = safeHeaderValue(from)
        let domain = safeFrom.split(separator: "@").last.map(String.init) ?? "localhost"
        var lines = [
            "From: \(safeFrom)",
            "To: \(safeHeaderValue(to.joined(separator: ", ")))",
        ]
        if let replyTo, !replyTo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Reply-To: \(safeHeaderValue(replyTo))")
        }
        if requestReadReceipt { lines.append("Disposition-Notification-To: \(safeFrom)") }
        if !cc.isEmpty { lines.append("Cc: \(safeHeaderValue(cc.joined(separator: ", ")))") }
        lines += [
            "Subject: \(encodeWord(safeHeaderValue(subject)))",
            "Date: \(formatRFC5322Date(Date()))",
            "Message-ID: <\(UUID().uuidString.lowercased())@\(domain)>",
        ]
        if let r = inReplyTo.map(safeHeaderValue), !r.isEmpty { lines += ["In-Reply-To: \(r)", "References: \(r)"] }
        lines.append("MIME-Version: 1.0")
        let b64 = Data(body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        let alternative = html.map { _ in "ackmail-alt-\(UUID().uuidString)" }
        func appendBody() {
            if let html, let alternative {
                lines += ["Content-Type: multipart/alternative; boundary=\"\(alternative)\"", "", "--\(alternative)", "Content-Type: text/plain; charset=utf-8", "Content-Transfer-Encoding: base64", "", b64, "--\(alternative)", "Content-Type: text/html; charset=utf-8", "Content-Transfer-Encoding: base64", "", Data(html.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed]), "--\(alternative)--"]
            } else {
                lines += ["Content-Type: text/plain; charset=utf-8", "Content-Transfer-Encoding: base64", "", b64]
            }
        }
        if attachments.isEmpty {
            appendBody()
        } else {
            let boundary = "ackmail-\(UUID().uuidString)"
            lines += ["Content-Type: multipart/mixed; boundary=\"\(boundary)\"", "", "--\(boundary)"]
            appendBody()
            for attachment in attachments {
                let filename = attachment.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "attachment"
                let ext = URL(fileURLWithPath: attachment.name).pathExtension
                let type = AttachmentPolicy.imageMIMEType(attachment.data) ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
                lines += ["--\(boundary)", "Content-Type: \(type)", "Content-Disposition: attachment; filename*=UTF-8''\(filename)", "Content-Transfer-Encoding: base64", "", attachment.data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])]
            }
            lines.append("--\(boundary)--")
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func buildCalendarReply(from: String, to: String, subject: String, body: String, calendar: String, inReplyTo: String? = nil) -> Data {
        let safeFrom = safeHeaderValue(from)
        let safeTo = safeHeaderValue(to)
        let safeSubject = safeHeaderValue(subject)
        let boundary = "ackmail-rsvp-\(UUID().uuidString)"
        let messageID = UUID().uuidString.lowercased()
        let plain = Data(body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        let ical = Data(calendar.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        var headers = [
            "From: \(safeFrom)", "To: \(safeTo)", "Subject: \(encodeWord(safeSubject))",
            "Date: \(formatRFC5322Date(Date(), utc: true))", "Message-ID: <\(messageID)@\(safeFrom.split(separator: "@").last.map(String.init) ?? "localhost")>"
        ]
        if let replyTo = inReplyTo.map(safeHeaderValue)?.trimmingCharacters(in: .whitespacesAndNewlines), !replyTo.isEmpty {
            headers.append("In-Reply-To: \(replyTo)")
            headers.append("References: \(replyTo)")
        }
        let lines = headers + [
            "MIME-Version: 1.0", "Content-Type: multipart/alternative; boundary=\"\(boundary)\"", "",
            "--\(boundary)", "Content-Type: text/plain; charset=utf-8", "Content-Transfer-Encoding: base64", "", plain,
            "--\(boundary)", "Content-Type: text/calendar; method=REPLY; charset=utf-8; component=VEVENT",
            "Content-Transfer-Encoding: base64", "", ical, "--\(boundary)--", ""
        ]
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    /// Short plain-text preview for the message list.
    static func preview(_ raw: Data) -> String {
        let p = parse(raw)
        var t = p.text ?? ""
        if t.isEmpty, let h = p.html { t = stripTags(h) }
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(t.prefix(180))
    }

    static func stripTags(_ html: String) -> String {
        html.replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
