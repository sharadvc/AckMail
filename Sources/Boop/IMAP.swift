import Foundation

struct Resp { var head: String; var lits: [Data] }

final class IMAPSession {
    private let conn: Conn
    private var tag = 0
    private var capabilities: Set<String>?
    private var lastCommandCompletion: String?

    init(_ a: Account, _ password: String, deadline: TimeInterval = 45, diagnoseCapabilities: Bool = false) throws {
        try a.validateTLSConsent()
        guard a.imapSecurity != .none || MailTransportSecurity.permitsPlaintext(host: a.imapHost) else {
            throw MailError("Unencrypted IMAP is allowed only for a local loopback server. Select SSL/TLS or STARTTLS.")
        }
        conn = try Conn(host: a.imapHost, port: a.imapPort, implicitTLS: a.imapSecurity == .ssl, insecure: a.insecureTLS, deadline: deadline)
        let greeting = String(decoding: try conn.readLine(), as: UTF8.self)
        guard greeting.hasPrefix("* OK") || greeting.hasPrefix("* PREAUTH") else { throw MailError("Unexpected server greeting: \(greeting)") }
        if a.imapSecurity == .starttls {
            _ = try command("STARTTLS")
            conn.enableTLS()
        }
        // Capabilities can change across TLS and authentication.
        capabilities = nil
        if diagnoseCapabilities {
            _ = try command("CAPABILITY")
            print("pre-auth: " + (capabilities ?? []).sorted().joined(separator: " "))
        }
        if a.oauth != nil {
            let token = try OAuth.accessToken(a)
            do { _ = try command("AUTHENTICATE XOAUTH2 \(OAuth.xoauth2(user: a.email, token: token))") }
            catch {
                conn.close()
                let reason = error.localizedDescription
                if a.oauth == .microsoft && reason.localizedCaseInsensitiveContains("user is authenticated but not connected") {
                    throw MailError("Microsoft signed you in but could not connect to the mailbox. Confirm that the Microsoft account you selected is \(a.email), and that IMAP access is enabled in Outlook.com settings. Server: \(reason)")
                }
                throw MailError("The mail server rejected sign-in: \(reason)")
            }
        } else {
            _ = try command("LOGIN \(IMAPSession.q(a.username)) \(IMAPSession.q(password))")
        }
    }

    func reportAuthenticatedCapabilities() throws {
        _ = try command("CAPABILITY")
        let caps = capabilities ?? []
        print("post-auth: " + caps.sorted().joined(separator: " "))
        guard caps.contains("ENABLE") else { print("ENABLE: not advertised"); return }
        let extensions = ["QRESYNC", "CONDSTORE"].filter { caps.contains($0) }
        guard !extensions.isEmpty else { print("ENABLE: no sync extensions advertised"); return }
        do {
            let responses = try command("ENABLE " + extensions.joined(separator: " "))
            let enabled = responses.filter { $0.head.uppercased().hasPrefix("* ENABLED") }
                .map { $0.head.uppercased() }.joined(separator: " ")
            print("ENABLE: OK " + enabled)
        } catch { print("ENABLE: rejected") }
    }

    static func q(_ s: String) -> String {
        let safe = String(s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? "\u{FFFD}" : String($0) }.joined())
        return "\"" + safe.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    func close() {
        if !conn.timedOut {
            // Best-effort LOGOUT without blocking on an extra server round-trip during teardown.
            tag += 1
            _ = try? conn.write("A\(tag) LOGOUT\r\n")
        }
        conn.close()
    }

    @discardableResult
    func command(_ cmd: String) throws -> [Resp] {
        lastCommandCompletion = nil
        tag += 1
        let t = "A\(tag)"
        try conn.write("\(t) \(cmd)\r\n")
        var resps = [Resp]()
        var responseBytes = 0
        var responseLines = 0
        while true {
            var head = String(decoding: try conn.readLine(), as: UTF8.self)
            responseBytes += head.utf8.count
            responseLines += 1
            guard responseBytes <= 128 * 1024 * 1024, responseLines <= 100_000 else {
                throw MailError("The mail server response exceeded AckMail's safety limit.")
            }
            if head.hasPrefix("+") { try conn.write("\r\n"); continue }   // SASL error continuation: ask server to finish with a tagged NO
            var lits = [Data]()
            let status = head.uppercased().split(separator: " ", maxSplits: 2)
            let statusLine = head.hasPrefix(t + " ") || (status.first == "*" && status.count > 1 && ["OK", "NO", "BAD", "BYE", "PREAUTH"].contains(String(status[1])))
            // Braces in tagged/untagged human-readable status text are not literals.
            while !statusLine, head.hasSuffix("}") {
                guard let open = head.lastIndex(of: "{") else { throw MailError("Malformed mail server literal.") }
                let digits = head[head.index(after: open)..<head.index(before: head.endIndex)]
                guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }), let n = Int(digits) else {
                    throw MailError("Malformed mail server literal.")
                }
                guard n >= 0, n <= 128 * 1024 * 1024 - responseBytes else {
                    throw MailError("The mail server response exceeded AckMail's safety limit.")
                }
                head.removeSubrange(open...)
                lits.append(try conn.readBytes(n))
                responseBytes += n
                head += "\u{1}\(lits.count - 1)\u{1}" + String(decoding: try conn.readLine(), as: UTF8.self)
                responseBytes += head.utf8.count
                responseLines += 1
                guard responseBytes <= 128 * 1024 * 1024, responseLines <= 100_000 else {
                    throw MailError("The mail server response exceeded AckMail's safety limit.")
                }
            }
            recordCapabilities(head)
            if head.hasPrefix(t + " ") {
                let rest = head.dropFirst(t.count + 1)
                if rest.split(separator: " ", maxSplits: 1).first?.uppercased() == "OK" {
                    lastCommandCompletion = String(rest)
                    return resps
                }
                let msg = rest.drop(while: { $0 != " " }).trimmingCharacters(in: .whitespaces)
                throw MailError(msg.isEmpty ? String(rest) : msg)
            }
            resps.append(Resp(head: head, lits: lits))
        }
    }

    private func recordCapabilities(_ line: String) {
        let upper = line.uppercased()
        let values: Substring
        if upper.hasPrefix("* CAPABILITY ") {
            values = upper.dropFirst("* CAPABILITY ".count)[...]
        } else if let start = upper.range(of: "[CAPABILITY "),
                  let end = upper[start.upperBound...].firstIndex(of: "]") {
            values = upper[start.upperBound..<end]
        } else { return }
        capabilities = Set(values.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    }

    /// iCloud's IMAP endpoint can complete a CHARSET-qualified search without
    /// sending the traditional SEARCH response. Retry without CHARSET (the
    /// UTF8=ACCEPT form) before treating that as a failed mailbox search.
    private func searchUIDs(_ criteria: String, mailbox: String) throws -> [UInt32] {
        var qualified: [Resp] = []
        var qualifiedError: Error?
        do {
            qualified = try command("UID SEARCH CHARSET UTF-8 \(criteria)")
            if let result = Self.searchUIDs(in: qualified) { return result }
            if Self.isCompletedEmptySearch(qualified, completion: lastCommandCompletion) { return [] }
        } catch {
            qualifiedError = error
        }

        var utf8Accept: [Resp] = []
        do {
            utf8Accept = try command("UID SEARCH \(criteria)")
            if let result = Self.searchUIDs(in: utf8Accept) { return result }
            if Self.isCompletedEmptySearch(utf8Accept, completion: lastCommandCompletion) { return [] }
        } catch {
            if qualifiedError == nil { qualifiedError = error }
        }

        let details = (qualified + utf8Accept).map(\.head)
            .filter { $0.hasPrefix("*") }
            .suffix(4)
            .joined(separator: " | ")
        let serverError = qualifiedError.map { " \($0.localizedDescription)" } ?? ""
        let suffix = details.isEmpty ? serverError : " Server response: \(details)\(serverError)"
        throw MailError("Server did not return search results for \(mailbox).\(suffix)")
    }

    private static func searchUIDs(in responses: [Resp]) -> [UInt32]? {
        if let response = responses.first(where: { $0.head.hasPrefix("* SEARCH") }) {
            return response.head.split(whereSeparator: { $0.isWhitespace })
                .dropFirst(2).compactMap { UInt32($0) }
        }
        // A few servers return ESEARCH even when the client did not request
        // RETURN data. Accept its UID ALL sequence set as an equivalent result.
        guard let response = responses.first(where: { $0.head.hasPrefix("* ESEARCH") }) else { return nil }
        let fields = response.head.split(whereSeparator: { $0.isWhitespace })
        guard let allIndex = fields.firstIndex(where: { $0.uppercased() == "ALL" }), allIndex + 1 < fields.count else {
            return []
        }
        var result: [UInt32] = []
        for range in fields[allIndex + 1].split(separator: ",") {
            let bounds = range.split(separator: ":")
            guard let first = bounds.first.flatMap({ UInt32($0) }) else { continue }
            let last = bounds.count > 1 ? bounds.last.flatMap({ UInt32($0) }) ?? first : first
            let low = min(first, last), high = max(first, last)
            guard high - low <= 100_000 else { continue }
            result.append(contentsOf: low...high)
        }
        return result
    }

    /// iCloud omits `* SEARCH` for some empty matches but still completes the
    /// request with `OK SEARCH completed`. Treat that specific response as an
    /// empty result; other missing responses still fall through to the retry.
    private static func isCompletedEmptySearch(_ responses: [Resp], completion: String?) -> Bool {
        guard !responses.contains(where: { $0.head.hasPrefix("* SEARCH") || $0.head.hasPrefix("* ESEARCH") }),
              let completion else { return false }
        return completion.localizedCaseInsensitiveContains("SEARCH completed")
    }

    // MARK: operations
    static func test(_ a: Account, _ pw: String) throws {
        let s = try IMAPSession(a, pw)
        s.close()
    }

    enum IdleResult { case changed, timedOut, unsupported }

    static func waitForInboxChange(_ a: Account, _ pw: String, mailbox: String = "INBOX", onReady: () -> Void = {}) throws -> IdleResult {
        let s = try IMAPSession(a, pw)
        defer { s.conn.close() }
        let caps = try s.command("CAPABILITY").flatMap { $0.head.uppercased().split(separator: " ") }
        guard caps.contains("IDLE") else { return .unsupported }
        _ = try s.command("SELECT \(q(mailbox))")
        s.tag += 1
        let tag = "A\(s.tag)"
        try s.conn.write("\(tag) IDLE\r\n")
        var changed = false
        do {
            while true {
                let line = String(decoding: try s.conn.readLine(), as: UTF8.self)
                if line.hasPrefix("+") { break }
                if line.hasPrefix(tag + " ") { throw MailError("Server refused IDLE.") }
                if line.hasPrefix("* BYE") { throw MailError("Mail server disconnected.") }
                if line.contains(" EXISTS") || line.contains(" EXPUNGE") || line.contains(" FETCH ") { changed = true }
            }
            onReady()
            while !changed {
                let line = String(decoding: try s.conn.readLine(), as: UTF8.self)
                if line.hasPrefix("* BYE") { throw MailError("Mail server disconnected.") }
                if line.hasPrefix(tag + " ") { throw MailError("IDLE ended unexpectedly.") }
                changed = line.contains(" EXISTS") || line.contains(" EXPUNGE") || line.contains(" FETCH ")
            }
            try s.conn.write("DONE\r\n")
            while true {
                let line = String(decoding: try s.conn.readLine(), as: UTF8.self)
                if line.hasPrefix(tag + " OK") { return .changed }
                if line.hasPrefix(tag + " ") || line.hasPrefix("* BYE") { throw MailError("IDLE could not finish.") }
            }
        } catch {
            if s.conn.timedOut { return .timedOut }
            throw error
        }
    }

    static func inbox(_ a: Account, _ pw: String, limit: Int = 40) throws -> InboxSnapshot {
        let r = try sync(a, pw, mailbox: "INBOX", role: .inbox, known: nil, limit: limit)
        return InboxSnapshot(messages: r.fetched, unseen: r.unseen)
    }

    /// Lists the account's folders and maps them to roles (SPECIAL-USE flags first, then common names).
    static func folders(_ a: Account, _ pw: String) throws -> [Folder] {
        let s = try IMAPSession(a, pw)
        defer { s.close() }
        var out: [Folder] = []
        for r in try s.command("LIST \"\" \"*\"") where r.head.hasPrefix("* LIST") {
            guard let m = r.head.captures(#"^\* LIST \(([^)]*)\) (?:"[^"]*"|NIL) (.+)$"#) else { continue }
            if m[1].lowercased().contains("\\noselect") { continue }
            var name = m[2].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\"") && name.hasSuffix("\"") && name.count >= 2 { name = String(name.dropFirst().dropLast()) }
            out.append(Folder(name: name, role: role(flags: m[1], name: name) ?? .other))
        }
        return out
    }

    static func role(flags: String, name: String) -> FolderRole? {
        if name.caseInsensitiveCompare("INBOX") == .orderedSame { return .inbox }
        let f = flags.lowercased()
        if f.contains("\\sent") { return .sent }
        if f.contains("\\drafts") { return .drafts }
        if f.contains("\\trash") { return .trash }
        if f.contains("\\junk") { return .junk }
        if f.contains("\\archive") || f.contains("\\all") { return .archive }
        let n = name.lowercased()
        if n.contains("sent") { return .sent }
        if n.contains("draft") { return .drafts }
        if n.contains("trash") || n.contains("deleted") { return .trash }
        if n.contains("junk") || n.contains("spam") { return .junk }
        if n.contains("archive") { return .archive }
        return nil
    }

    /// Result of one sync pass over a mailbox.
    struct MailboxIdentityChanged: LocalizedError {
        var errorDescription: String? { "The mailbox identity changed. Refreshing its saved history." }
    }

    struct SyncResult: Sendable {
        var fetched: [MailMessage]     // full headers for messages newer than the caller's last UID
        var read: [UInt32: Bool]       // read state of every message in the synced window (newest `limit`)
        var unseen: Int
        var flagged: [UInt32: Bool] = [:]
        var allFlags: [UInt32: Set<String>] = [:]
        var mailboxIsEmpty = false
        var uidValidity: UInt64? = nil
        var reconcilesWholeMailbox = false
    }

    /// With a known UID, reconcile flags across the mailbox in bounded batches.
    /// Only newer UIDs require headers. Initial history is handled by backfill.
    static func sync(_ a: Account, _ pw: String, mailbox: String, role: FolderRole, known: UInt32?,
                     limit: Int = 40, expectedValidity: UInt64? = nil) throws -> SyncResult {
        let s = try IMAPSession(a, pw)
        defer { s.close() }
        // Prefer O(1) STATUS (UNSEEN) before SELECT instead of SEARCH UNSEEN, which transfers
        // thousands of sequence numbers on large mailboxes. Fall back to SEARCH UNSEEN if unsupported.
        var unseenFromStatus: Int? = nil
        if let statusResps = try? s.command("STATUS \(q(mailbox)) (UNSEEN)") {
            for r in statusResps where r.head.hasPrefix("* STATUS") {
                if let m = r.head.captures(#"(?i)UNSEEN\s+(\d+)"#), let count = Int(m[1]) {
                    unseenFromStatus = count
                }
            }
        }
        var exists: Int?
        let selected = try s.command("SELECT \(q(mailbox))")
        for r in selected {
            if let m = r.head.captures(#"^\* (\d+) EXISTS"#) { exists = Int(m[1]) }
        }
        let validity = selected.compactMap { $0.head.captures(#"(?i)UIDVALIDITY (\d+)"#).flatMap { UInt64($0[1]) } }.first
        guard let validity, validity > 0 else { throw MailboxIdentityChanged() }
        if let expectedValidity, expectedValidity != validity {
            throw MailboxIdentityChanged()
        }
        guard let exists else { throw MailError("The server did not report the message count for \(mailbox).") }
        var unseen: Int
        if let u = unseenFromStatus {
            unseen = u
        } else {
            unseen = 0
            for r in try s.command("SEARCH UNSEEN") where r.head.hasPrefix("* SEARCH") {
                unseen = r.head.split(separator: " ").dropFirst(2).count
            }
        }
        guard exists > 0 else { return SyncResult(fetched: [], read: [:], unseen: 0, mailboxIsEmpty: true, uidValidity: validity) }
        // Validate both sequence numbers and UID ordering before using a scan to remove cached rows.
        let verifiedKnown = expectedValidity == nil ? nil : known
        let start = verifiedKnown == nil ? max(1, exists - limit + 1) : 1
        var read = [UInt32: Bool]()
        var flagged = [UInt32: Bool]()
        var allFlags = [UInt32: Set<String>]()
        var previousUID: UInt32 = 0
        // Flag-only replies are small. Stay below the command parser's line cap
        // while avoiding a network round trip for every 2,000 messages.
        let flagBatchSize = 10_000
        for first in stride(from: start, through: exists, by: flagBatchSize) {
            let last = first + min(flagBatchSize - 1, exists - first)
            let responses = try s.command("FETCH \(first):\(last) (UID FLAGS)")
            guard !responses.contains(where: { $0.head.hasSuffix(" EXPUNGE") }) else {
                throw MailError("The mailbox changed during refresh. Please retry.")
            }
            var bySequence: [Int: (uid: UInt32, flags: Set<String>)] = [:]
            bySequence.reserveCapacity(last - first + 1)
            for r in responses {
                guard let sequence = r.head.captures(#"^\* (\d+) FETCH "#).flatMap({ Int($0[1]) }),
                      (first...last).contains(sequence),
                      let uid = extractUID(from: r.head) else { continue }
                let flags = try parseFlags(r.head)
                // An unsolicited FETCH can repeat a sequence. Use its latest flags.
                bySequence[sequence] = (uid, flags)
            }
            for sequence in first...last {
                guard let (uid, flags) = bySequence[sequence], uid > previousUID else {
                    throw MailError("The mailbox changed during refresh. Please retry.")
                }
                previousUID = uid
                allFlags[uid] = flags
                flagged[uid] = flags.contains("\\flagged")
                read[uid] = flags.contains("\\seen")
            }
        }
        let wanted = RustCore.newUIDs(Array(read.keys), known: verifiedKnown)
        guard !wanted.isEmpty else {
            return SyncResult(fetched: [], read: read, unseen: unseen, flagged: flagged, allFlags: allFlags, uidValidity: validity, reconcilesWholeMailbox: start == 1)
        }
        let ordered = wanted.sorted()
        var fetched: [MailMessage] = []
        for first in stride(from: 0, to: ordered.count, by: historyBatchSize) {
            let set = ordered[first..<min(first + historyBatchSize, ordered.count)].map(String.init).joined(separator: ",")
            let resps = try s.command("UID FETCH \(set) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID REFERENCES IN-REPLY-TO CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTO-SUBMITTED PRECEDENCE)] BODY.PEEK[TEXT]<0.400>)")
            fetched.append(contentsOf: try parse(resps, a, mailbox: mailbox, role: role).filter { wanted.contains($0.uid) })
        }
        guard fetched.count == wanted.count, Set(fetched.map(\.uid)) == wanted else {
            throw MailError("Some messages changed or could not be loaded in \(mailbox). Please retry.")
        }
        return SyncResult(fetched: fetched, read: read, unseen: unseen, flagged: flagged, allFlags: allFlags, uidValidity: validity, reconcilesWholeMailbox: start == 1)
    }

    /// Fetches only list identity and unsubscribe headers for every message in a mailbox.
    static func subscriptionMessages(_ a: Account, _ pw: String, mailbox: String) throws -> [MailMessage] {
        let s = try IMAPSession(a, pw)
        defer { s.close() }
        _ = try s.command("EXAMINE \(q(mailbox))")
        let search = try s.command("UID SEARCH ALL")
        guard let result = search.first(where: { $0.head.hasPrefix("* SEARCH") }) else {
            throw MailError("Mail server did not return subscription scan results.")
        }
        let uids = result.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) }
        guard !uids.isEmpty else { return [] }
        var found: [MailMessage] = []
        for start in stride(from: 0, to: uids.count, by: 100) {
            let batch = uids[start..<min(start + 100, uids.count)]
            let set = batch.map(String.init).joined(separator: ",")
            let responses = try s.command(
                "UID FETCH \(set) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTO-SUBMITTED PRECEDENCE)])"
            )
            found += try parse(responses, a, mailbox: mailbox, role: .inbox)
        }
        return found
    }

    struct BackfillResult {
        let messages: [MailMessage]
        let remaining: Int
        let serverUIDs: Set<UInt32>
        let uidValidity: UInt64?
        let unreadUIDs: Set<UInt32>?
    }

    /// Limit each history download so the UI can publish progress and resume safely.
    static let historyBatchSize = 250

    /// Load missing messages in bounded batches; a fresh UID search makes this resumable after interruption.
    static func backfill(_ a: Account, _ pw: String, mailbox: String, role: FolderRole,
                         known: Set<UInt32>, expectedValidity: UInt64? = nil, limit: Int = 100,
                         includeFlags: Bool = false) throws -> BackfillResult {
        let interval = PerfTelemetry.shared.beginInterval("BackfillBatch")
        defer { PerfTelemetry.shared.endInterval("BackfillBatch", interval) }
        let s = try IMAPSession(a, pw)
        defer { s.close() }
        let selected = try s.command("EXAMINE \(q(mailbox))")
        let uidValidity = selected.compactMap { $0.head.captures(#"(?i)UIDVALIDITY (\d+)"#).flatMap { UInt64($0[1]) } }.first
        // On a new or changed UIDVALIDITY, old UIDs cannot safely identify messages.
        let effectiveKnown = uidValidity != nil && uidValidity != expectedValidity ? Set<UInt32>() : known
        let responses = try s.command("UID SEARCH ALL")
        guard responses.contains(where: { $0.head.hasPrefix("* SEARCH") }) else { throw MailError("Server did not return the mailbox search results.") }
        let ids = responses.filter { $0.head.hasPrefix("* SEARCH") }
            .flatMap { $0.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) } }
        var unread: Set<UInt32>?
        if includeFlags {
            let flags = try s.command("UID SEARCH UNSEEN")
            guard flags.contains(where: { $0.head.hasPrefix("* SEARCH") }) else { throw MailError("Server did not return unread flags.") }
            unread = Set(flags.filter { $0.head.hasPrefix("* SEARCH") }
                .flatMap { $0.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) } })
        }
        let missing = ids.filter { !effectiveKnown.contains($0) }.sorted(by: >)
        let batch = Array(missing.prefix(limit))
        guard !batch.isEmpty else { return BackfillResult(messages: [], remaining: 0, serverUIDs: Set(ids), uidValidity: uidValidity, unreadUIDs: unread) }
        let set = batch.map(String.init).joined(separator: ",")
        let responses2 = try s.command("UID FETCH \(set) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID REFERENCES IN-REPLY-TO CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTO-SUBMITTED PRECEDENCE)] BODY.PEEK[TEXT]<0.400>)")
        let found = try parse(responses2, a, mailbox: mailbox, role: role)
        guard Set(found.map(\.uid)) == Set(batch) else {
            throw MailError("Some older messages changed or could not be loaded in \(mailbox). Please retry.")
        }
        return BackfillResult(messages: found, remaining: max(0, missing.count - batch.count), serverUIDs: Set(ids), uidValidity: uidValidity, unreadUIDs: unread)
    }

    /// Persistent per-folder backfill session: connects, authenticates, EXAMINEs, and runs
    /// UID SEARCH ALL once per folder, then streams bounded UID FETCH batches over the same TLS socket.
    final class BackfillSession {
        private let account: Account
        private let mailbox: String
        private let role: FolderRole
        private let session: IMAPSession
        let uidValidity: UInt64?
        let serverUIDs: Set<UInt32>
        private var unreadUIDs: Set<UInt32>?
        private var pendingUIDs: [UInt32]
        private var offset: Int = 0

        var remaining: Int { max(0, pendingUIDs.count - offset) }

        init(_ a: Account, _ pw: String, mailbox: String, role: FolderRole,
             known: Set<UInt32>, expectedValidity: UInt64? = nil, includeFlags: Bool = true) throws {
            self.account = a
            self.mailbox = mailbox
            self.role = role
            self.session = try IMAPSession(a, pw, deadline: 120)
            do {
                let selected = try session.command("EXAMINE \(IMAPSession.q(mailbox))")
                let validity = selected.compactMap { $0.head.captures(#"(?i)UIDVALIDITY (\d+)"#).flatMap { UInt64($0[1]) } }.first
                self.uidValidity = validity
                let effectiveKnown = validity != nil && validity != expectedValidity ? Set<UInt32>() : known
                let responses = try session.command("UID SEARCH ALL")
                guard responses.contains(where: { $0.head.hasPrefix("* SEARCH") }) else {
                    throw MailError("Server did not return the mailbox search results.")
                }
                let ids = responses.filter { $0.head.hasPrefix("* SEARCH") }
                    .flatMap { $0.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) } }
                self.serverUIDs = Set(ids)
                if includeFlags {
                    let flags = try session.command("UID SEARCH UNSEEN")
                    guard flags.contains(where: { $0.head.hasPrefix("* SEARCH") }) else {
                        throw MailError("Server did not return unread flags.")
                    }
                    self.unreadUIDs = Set(flags.filter { $0.head.hasPrefix("* SEARCH") }
                        .flatMap { $0.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) } })
                }
                self.pendingUIDs = ids.filter { !effectiveKnown.contains($0) }.sorted(by: >)
            } catch {
                self.session.close()
                throw error
            }
        }

        func fetchNextBatch(limit: Int = IMAPSession.historyBatchSize) throws -> BackfillResult {
            let interval = PerfTelemetry.shared.beginInterval("BackfillBatch")
            defer { PerfTelemetry.shared.endInterval("BackfillBatch", interval) }
            let flags = unreadUIDs
            unreadUIDs = nil // Only return unread flags on the first batch
            guard offset < pendingUIDs.count else {
                return BackfillResult(messages: [], remaining: 0, serverUIDs: serverUIDs, uidValidity: uidValidity, unreadUIDs: flags)
            }
            let end = min(offset + max(1, limit), pendingUIDs.count)
            let batch = Array(pendingUIDs[offset..<end])
            let set = batch.map(String.init).joined(separator: ",")
            let responses = try session.command("UID FETCH \(set) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID REFERENCES IN-REPLY-TO CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTO-SUBMITTED PRECEDENCE)] BODY.PEEK[TEXT]<0.400>)")
            let found = try IMAPSession.parse(responses, account, mailbox: mailbox, role: role)
            guard Set(found.map(\.uid)) == Set(batch) else {
                throw MailError("Some older messages changed or could not be loaded in \(mailbox). Please retry.")
            }
            offset = end
            return BackfillResult(messages: found, remaining: remaining, serverUIDs: serverUIDs, uidValidity: uidValidity, unreadUIDs: flags)
        }

        func close() {
            session.close()
        }
    }

    /// Search the server inbox, then fetch only the newest matching headers and previews.
    static func search(_ a: Account, _ pw: String, mailbox: String, query: String, includeBodies: Bool,
                       role: FolderRole = .inbox, limit: Int = 30, criteria: String? = nil) throws -> [MailMessage] {
        try searchPage(a, pw, mailbox: mailbox, query: query, includeBodies: includeBodies,
                       role: role, limit: limit, criteria: criteria).messages
    }

    struct SearchPage {
        let messages: [MailMessage]
        let nextBefore: UInt32?
    }

    /// Searches an entire mailbox in one IMAP session and fetches matching headers in bounded batches.
    /// Unlike cursor paging, the server's UID SEARCH is performed only once, even for very large mailboxes.
    static func searchAll(_ a: Account, _ pw: String, mailbox: String, role: FolderRole,
                          criteria: String, batchSize: Int = 200) throws -> [MailMessage] {
        try searchHeaders(a, pw, mailbox: mailbox, role: role, criteria: criteria, batchSize: batchSize).messages
    }

    /// Count every server match but fetch at most `limit` headers for read-only previews.
    static func searchHeaders(_ a: Account, _ pw: String, mailbox: String, role: FolderRole,
                              criteria: String, batchSize: Int = 200, limit: Int? = nil) throws -> (messages: [MailMessage], total: Int) {
        let s = try IMAPSession(a, pw, deadline: 180)
        defer { s.close() }
        _ = try s.command("EXAMINE \(q(mailbox))")
        let uids = try s.searchUIDs(criteria, mailbox: mailbox).sorted(by: >)
        guard !uids.isEmpty else { return ([], 0) }
        let selected = limit.map { Array(uids.prefix(max(0, $0))) } ?? uids
        let size = max(1, min(batchSize, 500))
        var messages: [MailMessage] = []
        messages.reserveCapacity(selected.count)
        for start in stride(from: 0, to: selected.count, by: size) {
            let batch = selected[start..<min(start + size, selected.count)]
            let set = batch.map(String.init).joined(separator: ",")
            let fetched = try s.command("UID FETCH \(set) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID REFERENCES IN-REPLY-TO CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTO-SUBMITTED PRECEDENCE)] BODY.PEEK[TEXT]<0.400>)")
            let parsed = try parse(fetched, a, mailbox: mailbox, role: role)
            guard Set(parsed.map(\.uid)) == Set(batch) else {
                throw MailError("Some search results changed or could not be loaded in \(mailbox). Please retry.")
            }
            messages += parsed
        }
        return (messages.sorted { $0.uid > $1.uid }, uids.count)
    }

    static func searchPage(_ a: Account, _ pw: String, mailbox: String, query: String, includeBodies: Bool,
                           role: FolderRole, limit: Int = 100, criteria: String? = nil, beforeUID: UInt32? = nil) throws -> SearchPage {
        if let beforeUID, beforeUID <= 1 { return SearchPage(messages: [], nextBefore: nil) }
        let s = try IMAPSession(a, pw)
        defer { s.close() }
        _ = try s.command("EXAMINE \(q(mailbox))")
        let term = q(query)
        var searchCriteria = criteria ?? (includeBodies ? "TEXT \(term)" : "OR OR FROM \(term) SUBJECT \(term) TO \(term)")
        if let beforeUID { searchCriteria += " UID 1:\(beforeUID - 1)" }
        let all = try s.searchUIDs(searchCriteria, mailbox: mailbox).sorted()
        let ids = all.suffix(max(1, limit))
        guard !ids.isEmpty else { return SearchPage(messages: [], nextBefore: nil) }
        let set = ids.map(String.init).joined(separator: ",")
        let messages = try s.command("UID FETCH \(set) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID REFERENCES IN-REPLY-TO CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTO-SUBMITTED PRECEDENCE)] BODY.PEEK[TEXT]<0.400>)")
        return SearchPage(messages: try parse(messages, a, mailbox: mailbox, role: role),
                          nextBefore: all.count > ids.count ? ids.first : nil)
    }

    private static func parseFlags(_ head: String) throws -> Set<String> {
        guard let raw = head.captures(#"(?i)\bFLAGS \(([^)]*)\)"#)?[1], raw.utf8.count <= 32_768 else {
            throw MailError("The server returned missing or oversized message flags.")
        }
        let flags = raw.split(whereSeparator: { $0.isWhitespace })
        guard flags.count <= 128, flags.allSatisfy({ $0.utf8.count <= 256 }) else {
            throw MailError("The server returned oversized message flags.")
        }
        return Set(flags.map { $0.lowercased() })
    }

    private static func extractUID(from head: String) -> UInt32? {
        guard let range = head.range(of: "UID ", options: .caseInsensitive) else { return nil }
        let remainder = head[range.upperBound...]
        let token = remainder.prefix { !$0.isWhitespace && $0 != ")" }
        guard !token.isEmpty, token.utf8.allSatisfy({ (48...57).contains($0) }),
              let uid = UInt32(token), uid > 0 else { return nil }
        // Multiple UID fields in one response are not an identity.
        guard remainder.dropFirst(token.count).range(of: "UID ", options: .caseInsensitive) == nil else { return nil }
        return uid
    }

    private static func literalData(in r: Resp, matching marker: String) -> Data? {
        guard let range = r.head.range(of: marker) else { return nil }
        let substr = r.head[range.upperBound...]
        guard let start = substr.firstIndex(of: "\u{1}"),
              let end = substr[substr.index(after: start)...].firstIndex(of: "\u{1}") else { return nil }
        let idxStr = substr[substr.index(after: start)..<end]
        guard let idx = Int(idxStr), r.lits.indices.contains(idx) else { return nil }
        return r.lits[idx]
    }

    private static func parse(_ resps: [Resp], _ a: Account, mailbox: String, role: FolderRole) throws -> [MailMessage] {
        var out = [MailMessage]()
        out.reserveCapacity(resps.count)
        var seen = Set<UInt32>()
        for r in resps where r.head.contains(" FETCH ") {
            // Unsolicited flag/text replies are not complete message headers.
            guard let headerRaw = literalData(in: r, matching: "HEADER.FIELDS"), !headerRaw.isEmpty else { continue }
            guard r.head.hasSuffix(")"), let uid = extractUID(from: r.head), seen.insert(uid).inserted else {
                throw MailError("The server returned malformed or duplicate message headers. Refresh was not applied.")
            }
            let flags = try parseFlags(r.head)
            let isRead = flags.contains("\\seen")
            let textRaw = literalData(in: r, matching: "TEXT]") ?? Data()
            var combined = headerRaw
            combined.append(Data("\r\n".utf8))
            combined.append(textRaw)
            let h = MIME.headers(MIME.str(headerRaw))
            let sender = MIME.parseAddress(h["from"] ?? "")
            let subj = MIME.decodeWords(h["subject"] ?? "")
            out.append(MailMessage(accountID: a.id, uid: uid, mailbox: mailbox, role: role,
                                   fromName: sender.name, fromAddr: sender.addr,
                                   subject: subj.isEmpty ? "(no subject)" : subj,
                                   date: MIME.parseDate(h["date"]), isRead: isRead,
                                   messageID: h["message-id"] ?? "", preview: MIME.preview(combined), toAddresses: h["to"],
                                   references: h["references"], inReplyTo: h["in-reply-to"], threadMetadataVersion: 2,
                                   listUnsubscribe: h["list-unsubscribe"], listUnsubscribePost: h["list-unsubscribe-post"],
                                   listID: h["list-id"], autoSubmitted: h["auto-submitted"], precedence: h["precedence"],
                                   providerFlagged: flags.contains("\\flagged"), providerFlags: flags))
        }
        return out
    }

    /// A deliberate notification preview never selects read-write or updates flags.
    static func previewBody(_ account: Account, _ password: String, message: MailMessage,
                            expectedValidity: UInt64, ticket: MailboxActionTicket) throws -> MIME.Parsed {
        try ticket.validate(accountID: account.id, mailbox: message.mailbox)
        let session = try IMAPSession(account, password, deadline: 15)
        defer { session.close() }
        let selected = try session.command("EXAMINE \(q(message.mailbox))")
        let lines = selected.map(\.head) + [session.lastCommandCompletion ?? ""]
        let generations = lines.compactMap { $0.captures(#"(?i)\[UIDVALIDITY (\d+)\]"#).flatMap { UInt64($0[1]) } }
        guard expectedValidity > 0, !generations.isEmpty, generations.allSatisfy({ $0 == expectedValidity }) else {
            throw MailError("This mailbox changed. Refresh it before previewing this message.")
        }
        try ticket.validate(accountID: account.id, mailbox: message.mailbox)
        let responses = try session.command("UID FETCH \(message.uid) (BODY.PEEK[])")
        let bodies = responses.filter { !$0.lits.isEmpty }
        guard bodies.count == 1, let response = bodies.first, response.lits.count == 1,
              let uid = response.head.captures(#"(?i)\bUID (\d+)\b"#).flatMap({ UInt32($0[1]) }), uid == message.uid,
              let raw = response.lits.first else { throw MailError("This message is no longer available. Refresh the mailbox.") }
        guard !message.messageID.isEmpty, OfflineBodyStore.matches(raw, expectedMessageID: message.messageID) else {
            throw MailError("The message identity could not be confirmed. Refresh the mailbox.")
        }
        try ticket.validate(accountID: account.id, mailbox: message.mailbox)
        return MIME.parse(raw)
    }

    static func fetchRawBody(_ a: Account, _ pw: String, uid: UInt32, mailbox: String = "INBOX") throws -> Data {
        let s = try IMAPSession(a, pw, deadline: 60)
        defer { s.close() }
        try s.command("SELECT \(q(mailbox))")
        let resps = try s.command("UID FETCH \(uid) (BODY.PEEK[])")
        guard let raw = resps.first(where: { !$0.lits.isEmpty })?.lits.first else { throw MailError("Message not found.") }
        return raw
    }

    /// Speculative reads are read-only and skip large attachments before downloading.
    static func prefetchBody(_ a: Account, _ password: String, uid: UInt32, mailbox: String) throws -> (parsed: MIME.Parsed, raw: Data)? {
        let session = try IMAPSession(a, password, deadline: 15)
        defer { session.close() }
        _ = try session.command("EXAMINE \(q(mailbox))")
        let sizes = try session.command("UID FETCH \(uid) (RFC822.SIZE)")
        guard let size = sizes.compactMap({ $0.head.captures(#"RFC822.SIZE (\d+)"#).flatMap { Int($0[1]) } }).first,
              size > 0, size <= 2 * 1024 * 1024 else { return nil }
        let responses = try session.command("UID FETCH \(uid) (BODY.PEEK[])")
        guard let raw = responses.first(where: { !$0.lits.isEmpty })?.lits.first, raw.count <= 2 * 1024 * 1024 else { return nil }
        return (MIME.parse(raw), raw)
    }

    static func body(_ a: Account, _ pw: String, uid: UInt32, mailbox: String = "INBOX", markRead: Bool = false,
                     expectedValidity: UInt64? = nil, actionTicket: MailboxActionTicket? = nil) throws -> MIME.Parsed {
        try bodyWithRaw(a, pw, uid: uid, mailbox: mailbox, markRead: markRead,
                        expectedValidity: expectedValidity, actionTicket: actionTicket).parsed
    }

    static func bodyWithRaw(_ a: Account, _ pw: String, uid: UInt32, mailbox: String = "INBOX", markRead: Bool = false,
                            expectedValidity: UInt64? = nil, actionTicket: MailboxActionTicket? = nil) throws -> (parsed: MIME.Parsed, raw: Data) {
        let ticket: MailboxActionTicket? = markRead ? try requireTicket(actionTicket, accountID: a.id, mailbox: mailbox) : nil
        let s = try IMAPSession(a, pw, deadline: 120)
        defer { s.close() }
        if markRead { try s.selectForMutation(mailbox, expectedValidity: expectedValidity) }
        else { try s.command("SELECT \(q(mailbox))") }
        let resps = try s.command("UID FETCH \(uid) (BODY.PEEK[])")
        guard let raw = resps.first(where: { !$0.lits.isEmpty })?.lits.first else { throw MailError("Message not found (it may have been moved).") }
        if markRead {
            try ticket?.validate(accountID: a.id, mailbox: mailbox)
            _ = try s.command("UID STORE \(uid) +FLAGS.SILENT (\\Seen)")
        }
        return (MIME.parse(raw), raw)
    }

    private static func requireTicket(_ ticket: MailboxActionTicket?, accountID: UUID, mailbox: String) throws -> MailboxActionTicket {
        guard let ticket else { throw MailError("This action has no active mailbox epoch. Select the message again.") }
        try ticket.validate(accountID: accountID, mailbox: mailbox)
        return ticket
    }

    @discardableResult private func selectForMutation(_ mailbox: String, expectedValidity: UInt64?) throws -> UInt64 {
        let responses = try command("SELECT \(Self.q(mailbox))")
        guard let expectedValidity, expectedValidity > 0 else {
            throw MailError("This mailbox has no verified generation. Sync it before changing messages.")
        }
        let lines = responses.map(\.head) + [lastCommandCompletion ?? ""]
        let reported = lines.compactMap { $0.captures(#"(?i)\[UIDVALIDITY (\d+)\]"#).flatMap { UInt64($0[1]) } }
        guard !reported.isEmpty, reported.allSatisfy({ $0 == expectedValidity }) else {
            throw MailError("The mailbox identity could not be confirmed. Refresh this mailbox and select the message again.")
        }
        return expectedValidity
    }

    static func setRead(_ a: Account, _ pw: String, uid: UInt32, mailbox: String = "INBOX", read: Bool, expectedValidity: UInt64? = nil, actionTicket: MailboxActionTicket? = nil) throws {
        let ticket = try requireTicket(actionTicket, accountID: a.id, mailbox: mailbox)
        let s = try IMAPSession(a, pw)
        defer { s.close() }
        try s.selectForMutation(mailbox, expectedValidity: expectedValidity)
        try ticket.validate()
        try s.command("UID STORE \(uid) \(read ? "+" : "-")FLAGS.SILENT (\\Seen)")
    }

    private func serverCapabilities() throws -> Set<String> {
        if let capabilities { return capabilities }
        _ = try command("CAPABILITY")
        guard let capabilities else { throw MailError("The server did not report its IMAP capabilities.") }
        return capabilities
    }

    private func supportsMove() throws -> Bool { try serverCapabilities().contains("MOVE") }

    /// Copies to the destination first; only removes from the source once the copy succeeded.
    @discardableResult
    static func move(_ a: Account, _ pw: String, uid: UInt32, from mailbox: String, to dest: String,
                     expectedValidity: UInt64? = nil, messageID: String = "", actionTicket: MailboxActionTicket? = nil) throws -> MailboxUIDIdentity? {
        let ticket = try requireTicket(actionTicket, accountID: a.id, mailbox: mailbox)
        let s = try IMAPSession(a, pw)
        defer { s.conn.close() }
        let validity = try s.selectForMutation(mailbox, expectedValidity: expectedValidity)
        let matches = try s.command("UID SEARCH UID \(uid)")
        guard let found = searchUIDs(in: matches) else { throw MailError("The source message could not be checked.") }
        if !found.contains(uid), try s.supportsMove() {
            throw MailError("This message is no longer in the source folder. Refresh and try again.")
        }
        let context = MoveContext(account: a, password: pw, mailbox: mailbox, validity: validity,
                                  messageIDs: messageID.isEmpty ? [:] : [uid: messageID])
        let identities = try s.moveSelected(uids: [uid], to: dest, actionTicket: ticket, context: context)
        return identities[uid] ?? (try? resolveIdentity(messageID: messageID, account: a, password: pw, mailbox: dest))
    }

    private struct MoveContext {
        let account: Account
        let password: String
        let mailbox: String
        let validity: UInt64
        let messageIDs: [UInt32: String]
    }

    private func moveSelected(uids: [UInt32], to destination: String, actionTicket: MailboxActionTicket,
                              context: MoveContext) throws -> [UInt32: MailboxUIDIdentity] {
        if try supportsMove() {
            try actionTicket.validate(accountID: context.account.id, mailbox: context.mailbox)
            let responses = try command("UID MOVE \(uids.map(String.init).joined(separator: ",")) \(Self.q(destination))")
            return Self.copyIdentities(responses, completion: lastCommandCompletion, uids: uids, destination: destination)
        }
        guard try serverCapabilities().contains("UIDPLUS") else {
            throw MailError("The server does not support a safe move for this mailbox.")
        }
        return try copyMove(uids: uids, destination: destination, ticket: actionTicket, context: context)
    }

    private static func copyIdentities(_ responses: [Resp], completion: String?, uids: [UInt32], destination: String) -> [UInt32: MailboxUIDIdentity] {
        var identities: [UInt32: MailboxUIDIdentity] = [:]
        for line in responses.map(\.head) + [completion ?? ""] {
            guard let fields = line.captures(#"(?i)\[COPYUID (\d+) ([0-9:,]+) ([0-9:,]+)\]"#),
                  let validity = UInt64(fields[1]), validity > 0,
                  let sources = expandUIDSet(fields[2], limit: uids.count),
                  let targets = expandUIDSet(fields[3], limit: uids.count),
                  sources.count == targets.count, Set(sources) == Set(uids),
                  Set(targets).count == targets.count else { continue }
            for (source, target) in zip(sources, targets) {
                identities[source] = MailboxUIDIdentity(mailbox: destination, validity: validity, uid: target)
            }
        }
        return identities
    }

    private struct CopyInfo {
        let messageID: String
        let flags: Set<String>
        var stableFlags: Set<String> { flags.subtracting(["\\recent", "\\deleted"]) }
    }

    private func copyInfo(_ uids: [UInt32]) throws -> [UInt32: CopyInfo] {
        guard !uids.isEmpty else { return [:] }
        let responses = try command("UID FETCH \(uids.map(String.init).joined(separator: ",")) (UID FLAGS BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])")
        var result: [UInt32: CopyInfo] = [:]
        let requested = Set(uids)
        for response in responses {
            guard let raw = response.lits.first else { continue }
            guard let id = Self.extractUID(from: response.head), requested.contains(id) else {
                throw MailError("The message copy identity could not be checked. Nothing was removed.")
            }
            let messageID = MIME.headers(MIME.split(raw).head)["message-id"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let tokens = try Self.parseFlags(response.head)
            guard messageID.utf8.count <= 4096, tokens.count <= 128,
                  tokens.allSatisfy({ $0.utf8.count <= 256 }), result[id] == nil else {
                throw MailError("The message copy metadata is invalid. Nothing was removed.")
            }
            result[id] = CopyInfo(messageID: messageID, flags: tokens)
        }
        return result
    }

    private func destinationGeneration(_ mailbox: String) throws -> (validity: UInt64, next: UInt32?) {
        let responses = try command("EXAMINE \(Self.q(mailbox))")
        let lines = responses.map(\.head) + [lastCommandCompletion ?? ""]
        let validities = lines.compactMap { $0.captures(#"(?i)\[UIDVALIDITY (\d+)\]"#).flatMap { UInt64($0[1]) } }
        guard let validity = validities.first, validity > 0, validities.allSatisfy({ $0 == validity }) else {
            throw MailError("The destination generation could not be verified. Nothing was removed.")
        }
        let next = lines.compactMap { $0.captures(#"(?i)\[UIDNEXT (\d+)\]"#).flatMap { UInt32($0[1]) } }.first
        return (validity, next.flatMap { $0 > 0 ? $0 : nil })
    }

    private func recoverCopyIdentity(_ record: MoveCopyReceiptStore.Receipt) throws -> MailboxUIDIdentity {
        guard !record.messageID.isEmpty, let minimum = record.minimumDestinationUID else {
            throw MailError("A previous copy has no unique recovery identity. Source removal was refused; inspect both folders before moving it manually.")
        }
        let responses = try command("UID SEARCH UID \(minimum):* HEADER Message-ID \(Self.q(record.messageID))")
        guard let matches = Self.searchUIDs(in: responses), matches.count == 1,
              let uid = matches.first, uid >= minimum,
              let candidate = try copyInfo([uid])[uid], candidate.messageID == record.messageID else {
            throw MailError("A previous copy is missing or ambiguous. Source removal was refused; inspect both folders before moving it manually.")
        }
        return MailboxUIDIdentity(mailbox: record.destination, validity: record.destinationValidity, uid: uid)
    }

    private func copyMove(uids: [UInt32], destination: String, ticket: MailboxActionTicket,
                          context: MoveContext) throws -> [UInt32: MailboxUIDIdentity] {
        let lease = try MoveCopyReceiptStore.acquire(accountID: context.account.id, mailbox: context.mailbox)
        defer { withExtendedLifetime(lease) {} }
        var records = try MoveCopyReceiptStore.read(lease, validity: context.validity, uids: uids)
        let source = try copyInfo(uids)
        let target = try IMAPSession(context.account, context.password, deadline: 120)
        defer { target.close() }
        let generation = try target.destinationGeneration(destination)
        var fresh: [UInt32] = []
        var changed = false
        for uid in uids {
            if let record = records[uid] {
                guard record.destination.utf8.elementsEqual(destination.utf8), record.destinationValidity == generation.validity else {
                    throw MailError("The destination changed during a previous move. Source removal was refused; inspect both folders.")
                }
                if let current = source[uid] {
                    guard current.messageID == record.messageID, current.stableFlags == record.flags else {
                        throw MailError("The source changed during a previous move. It was preserved; inspect both folders.")
                    }
                }
            } else {
                guard let current = source[uid] else { throw MailError("The source message is no longer available. Refresh before retrying.") }
                if let expected = context.messageIDs[uid], !expected.isEmpty, expected != current.messageID {
                    throw MailError("The source message identity changed. Nothing was copied or removed.")
                }
                guard !current.flags.contains("\\deleted") else {
                    throw MailError("The source is already marked for deletion. Refresh or restore it in your provider before moving it.")
                }
                records[uid] = MoveCopyReceiptStore.Receipt(uid: uid, validity: context.validity,
                    messageID: current.messageID, flags: current.stableFlags, destination: destination,
                    destinationValidity: generation.validity, minimumDestinationUID: generation.next)
                fresh.append(uid)
            }
        }
        // Resolve earlier uncertain transfers before issuing any new copies.
        for uid in uids where !fresh.contains(uid) && records[uid]?.identity == nil {
            guard var record = records[uid] else { throw MailError("Missing move recovery information.") }
            record.identity = try target.recoverCopyIdentity(record)
            records[uid] = record
            changed = true
        }
        if !fresh.isEmpty {
            try ticket.validate(accountID: context.account.id, mailbox: context.mailbox)
            try MoveCopyReceiptStore.save(records, lease: lease)
            try ticket.validate()
            let responses = try command("UID COPY \(fresh.map(String.init).joined(separator: ",")) \(Self.q(destination))")
            let mapped = Self.copyIdentities(responses, completion: lastCommandCompletion, uids: fresh, destination: destination)
            for uid in fresh {
                guard var record = records[uid] else { throw MailError("Missing move recovery information.") }
                record.identity = mapped[uid]
                records[uid] = record
            }
            // Save COPYUID evidence immediately, including when Message-ID is
            // absent. A later verification failure must not lose that receipt.
            if mapped.count == fresh.count { try MoveCopyReceiptStore.save(records, lease: lease, confirmed: true) }
            // A selected read-only connection can retain its pre-COPY view.
            // Reopen it before searching/fetching the new UIDs, and confirm the
            // destination generation again before allowing source removal.
            guard try target.destinationGeneration(destination).validity == generation.validity else {
                throw MailError("The destination generation changed during the copy. The source was preserved.")
            }
            for uid in fresh where records[uid]?.identity == nil {
                guard var record = records[uid] else { throw MailError("Missing move recovery information.") }
                record.identity = try target.recoverCopyIdentity(record)
                records[uid] = record
            }
            changed = mapped.count != fresh.count
        }
        if changed { try MoveCopyReceiptStore.save(records, lease: lease, confirmed: true) }
        let identities = records.compactMapValues(\.identity)
        guard identities.count == uids.count, Set(identities.values.map(\.uid)).count == uids.count else {
            throw MailError("The copies could not be uniquely verified. Source removal was refused.")
        }
        let copied = try target.copyInfo(identities.values.map(\.uid))
        for uid in uids {
            guard let record = records[uid], let identity = identities[uid], identity.validity == generation.validity,
                  identity.uid >= (record.minimumDestinationUID ?? 1), let live = copied[identity.uid],
                  record.messageID.isEmpty || live.messageID == record.messageID else {
                throw MailError("A destination copy could not be verified. The source was preserved; inspect both folders.")
            }
        }
        let remaining = uids.filter { source[$0] != nil }
        if !remaining.isEmpty {
            let set = remaining.map(String.init).joined(separator: ",")
            try ticket.validate()
            try command("UID STORE \(set) +FLAGS.SILENT (\\Deleted)")
            try ticket.validate()
            try command("UID EXPUNGE \(set)")
        }
        MoveCopyReceiptStore.complete(lease, validity: context.validity, uids: uids)
        return identities
    }

    private static func expandUIDSet(_ value: String, limit: Int) -> [UInt32]? {
        var result: [UInt32] = []
        for item in value.split(separator: ",") {
            let bounds = item.split(separator: ":")
            guard (1...2).contains(bounds.count), let start = UInt32(bounds[0]), start > 0,
                  let endValue = bounds.last, let end = UInt32(endValue), end > 0 else { return nil }
            let count = UInt64(max(start, end)) - UInt64(min(start, end)) + 1
            guard count <= UInt64(max(0, limit - result.count)) else { return nil }
            var uid = start
            for index in 0..<Int(count) {
                result.append(uid)
                if index + 1 < Int(count) { uid = start <= end ? uid + 1 : uid - 1 }
            }
        }
        return result
    }

    /// Resolves identity and generation on the same selected connection.
    static func resolveIdentity(messageID: String, account: Account, password: String,
                                mailbox: String) throws -> MailboxUIDIdentity? {
        guard !messageID.isEmpty else { return nil }
        let s = try IMAPSession(account, password)
        defer { s.conn.close() }
        let selected = try s.command("SELECT \(q(mailbox))")
        let lines = selected.map(\.head) + [s.lastCommandCompletion ?? ""]
        guard let validity = lines.compactMap({ $0.captures(#"(?i)\[UIDVALIDITY (\d+)\]"#).flatMap { UInt64($0[1]) } }).first,
              validity > 0 else { throw MailError("The mailbox generation could not be verified.") }
        let responses = try s.command("UID SEARCH HEADER Message-ID \(q(messageID))")
        guard let matches = searchUIDs(in: responses), matches.count <= 1 else {
            throw MailError("The message identity is ambiguous.")
        }
        guard let uid = matches.first else { return nil }
        guard let candidate = try s.copyInfo([uid])[uid], candidate.messageID == messageID else {
            throw MailError("The message identity could not be verified exactly.")
        }
        return MailboxUIDIdentity(mailbox: mailbox, validity: validity, uid: uid)
    }

    static func undoMove(_ record: ArchiveUndoRecord, account: Account, password: String) throws {
        guard record.message.accountID == account.id else {
            throw MailError("This undo does not belong to the selected account.")
        }
        let ticket = try requireTicket(record.actionTicket, accountID: account.id, mailbox: record.destination.mailbox)
        let s = try IMAPSession(account, password)
        defer { s.conn.close() }
        let validity = try s.selectForMutation(record.destination.mailbox, expectedValidity: record.destination.validity)
        let uid = record.destination.uid
        let responses = try s.command("UID SEARCH UID \(uid)")
        guard let matches = searchUIDs(in: responses), matches == [uid] else {
            throw MailError("The moved message is no longer in its destination folder.")
        }
        let context = MoveContext(account: account, password: password, mailbox: record.destination.mailbox,
            validity: validity, messageIDs: record.message.messageID.isEmpty ? [:] : [uid: record.message.messageID])
        _ = try s.moveSelected(uids: [uid], to: record.message.mailbox, actionTicket: ticket, context: context)
    }

    /// Revalidates a prepared UID set after user approval, before any copies/deletes are attempted.
    static func existingUIDs(_ a: Account, _ pw: String, uids: [UInt32], mailbox: String) throws -> Set<UInt32> {
        guard !uids.isEmpty else { return [] }
        let s = try IMAPSession(a, pw, deadline: 60)
        defer { s.close() }
        _ = try s.command("EXAMINE \(q(mailbox))")
        var found = Set<UInt32>()
        for start in stride(from: 0, to: uids.count, by: 500) {
            let batch = uids[start..<min(start + 500, uids.count)]
            let set = batch.sorted().map(String.init).joined(separator: ",")
            let responses = try s.command("UID SEARCH UID \(set)")
            guard responses.contains(where: { $0.head.hasPrefix("* SEARCH") }) else {
                throw MailError("The server could not revalidate messages in \(mailbox).")
            }
            found.formUnion(responses.filter { $0.head.hasPrefix("* SEARCH") }
                .flatMap { $0.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) } })
        }
        return found
    }

    /// Moves batches over one IMAP connection; used for bulk subscription cleanup.
    static func moveMany(_ a: Account, _ pw: String, uids: [UInt32], from mailbox: String, to dest: String,
                         expectedValidity: UInt64? = nil, messageIDs: [UInt32: String] = [:], actionTicket: MailboxActionTicket? = nil)
        throws -> (moved: [UInt32], failed: [UInt32], identities: [UInt32: MailboxUIDIdentity]) {
        let ticket = try requireTicket(actionTicket, accountID: a.id, mailbox: mailbox)
        let s = try IMAPSession(a, pw, deadline: 120)
        defer { s.conn.close() }
        let validity = try s.selectForMutation(mailbox, expectedValidity: expectedValidity)
        var moved: [UInt32] = []
        var identities: [UInt32: MailboxUIDIdentity] = [:]
        let unique = Array(Set(uids)).sorted()
        for start in stride(from: 0, to: unique.count, by: 100) {
            let batch = Array(unique[start..<min(start + 100, unique.count)])
            do {
                let context = MoveContext(account: a, password: pw, mailbox: mailbox, validity: validity, messageIDs: messageIDs)
                let receipt = try s.moveSelected(uids: batch, to: dest, actionTicket: ticket, context: context)
                identities.merge(receipt) { _, new in new }
                moved.append(contentsOf: batch)
            } catch {
                return (moved, Array(unique[start...]), identities)
            }
        }
        // Failure to recover an undo identity must never turn a confirmed move into a retry.
        for uid in moved where identities[uid] == nil {
            if let messageID = messageIDs[uid] {
                identities[uid] = try? resolveIdentity(messageID: messageID, account: a, password: pw, mailbox: dest)
            }
        }
        return (moved, [], identities)
    }

    /// Finds a copied message by its RFC Message-ID so the UI can offer a reliable archive undo.
    static func uid(messageID: String, account: Account, password: String, mailbox: String) throws -> UInt32? {
        let s = try IMAPSession(account, password)
        defer { s.close() }
        _ = try s.command("SELECT \(q(mailbox))")
        let responses = try s.command("UID SEARCH HEADER Message-ID \(q(messageID))")
        guard let result = responses.first(where: { $0.head.hasPrefix("* SEARCH") }) else { return nil }
        let matches = result.head.split(separator: " ").dropFirst(2).compactMap { UInt32($0) }
        guard matches.count <= 1 else { throw MailError("Multiple copies match this message; restore it manually to avoid moving the wrong copy.") }
        return matches.first
    }

    /// Writes a user-requested draft to the provider's Drafts folder without sending it.
    static func appendDraft(_ a: Account, _ password: String, mailbox: String, raw: Data) throws {
        try appendMessage(a, password, mailbox: mailbox, raw: raw, flags: "\\Draft")
    }

    static func appendSent(_ a: Account, _ password: String, mailbox: String, raw: Data) throws {
        try appendMessage(a, password, mailbox: mailbox, raw: raw, flags: "\\Seen")
    }

    private static func appendMessage(_ a: Account, _ password: String, mailbox: String, raw: Data, flags: String) throws {
        let s = try IMAPSession(a, password)
        defer { s.close() }
        s.tag += 1
        let tag = "A\(s.tag)"
        try s.conn.write("\(tag) APPEND \(q(mailbox)) (\(flags)) {\(raw.count)}\r\n")
        let continuation = String(decoding: try s.conn.readLine(), as: UTF8.self)
        guard continuation.hasPrefix("+") else { throw MailError("The mail server did not accept a draft upload.") }
        try s.conn.write(raw)
        try s.conn.write("\r\n")
        while true {
            let response = String(decoding: try s.conn.readLine(), as: UTF8.self)
            if response.hasPrefix(tag + " OK") { return }
            if response.hasPrefix(tag + " ") { throw MailError("The mail server rejected the draft: \(response)") }
        }
    }

    static func trash(_ a: Account, _ pw: String, uid: UInt32, from mailbox: String = "INBOX",
                      expectedValidity: UInt64? = nil, actionTicket: MailboxActionTicket? = nil) throws {
        try move(a, pw, uid: uid, from: mailbox, to: a.trashFolder,
                 expectedValidity: expectedValidity, actionTicket: actionTicket)
    }

}

// MARK: SMTP
enum SMTP {
    private static func reply(_ c: Conn) throws -> (Int, String) {
        var text = ""
        while true {
            let line = String(decoding: try c.readLine(), as: UTF8.self)
            guard text.utf8.count + line.utf8.count <= 128 * 1024 else {
                throw MailError("The mail server response exceeded AckMail's safety limit.")
            }
            text += line + "\n"
            if line.count >= 4, line[line.index(line.startIndex, offsetBy: 3)] == " " || line.count == 3 {
                return (Int(line.prefix(3)) ?? 0, text)
            }
        }
    }

    private static func expect(_ c: Conn, _ ok: Set<Int>) throws -> String {
        let (code, text) = try reply(c)
        guard ok.contains(code) else { throw MailError("SMTP error: " + text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return text
    }

    static func authenticationError(_ response: String, isMicrosoft: Bool) -> String {
        if isMicrosoft && response.localizedCaseInsensitiveContains("SmtpClientAuthentication is disabled") {
            return "Microsoft blocked sending because SMTP authentication is disabled for this mailbox. Your reply was not sent. For a work or school account, ask your Microsoft 365 administrator to enable Authenticated SMTP for this mailbox. For a personal Outlook.com account, contact Microsoft Support. Keep your reply and try again after this is resolved."
        }
        return "The mail server rejected sign-in. Check the account connection and try again."
    }

    private static func validateMailbox(_ address: String) throws {
        guard address.utf8.count <= 254,
              address.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              MIME.emailAddresses(address) == [address] else {
            throw MailError("A recipient or sender address is invalid.")
        }
    }

    static func send(_ a: Account, _ pw: String, from: String, to: [String], raw: Data) throws {
        try validateMailbox(from)
        guard !to.isEmpty else { throw MailError("Add at least one valid recipient.") }
        for recipient in to { try validateMailbox(recipient) }
        try a.validateTLSConsent()
        guard a.smtpSecurity != .none || MailTransportSecurity.permitsPlaintext(host: a.smtpHost) else {
            throw MailError("Unencrypted SMTP is allowed only for a local loopback server. Select SSL/TLS or STARTTLS.")
        }
        let c = try Conn(host: a.smtpHost, port: a.smtpPort, implicitTLS: a.smtpSecurity == .ssl, insecure: a.insecureTLS)
        defer { c.close() }
        _ = try expect(c, [220])
        try c.write("EHLO boop.local\r\n"); _ = try expect(c, [250])
        if a.smtpSecurity == .starttls {
            try c.write("STARTTLS\r\n"); _ = try expect(c, [220])
            c.enableTLS()
            try c.write("EHLO boop.local\r\n"); _ = try expect(c, [250])
        }
        if a.oauth != nil {
            let token = try OAuth.accessToken(a)
            try c.write("AUTH XOAUTH2 \(OAuth.xoauth2(user: a.email, token: token))\r\n")
            let (code, text) = try reply(c)
            if code == 334 {
                try c.write("\r\n")
                let final = try? reply(c)
                throw MailError(authenticationError(text + "\n" + (final?.1 ?? ""), isMicrosoft: a.oauth == .microsoft))
            }
            guard code == 235 else { throw MailError(authenticationError(text, isMicrosoft: a.oauth == .microsoft)) }
        } else {
            let auth = Data("\0\(a.username)\0\(pw)".utf8).base64EncodedString()
            try c.write("AUTH PLAIN \(auth)\r\n"); _ = try expect(c, [235])
        }
        try c.write("MAIL FROM:<\(from)>\r\n"); _ = try expect(c, [250])
        for r in to { try c.write("RCPT TO:<\(r)>\r\n"); _ = try expect(c, [250, 251]) }
        try c.write("DATA\r\n"); _ = try expect(c, [354])
        try c.write(raw)
        try c.write("\r\n.\r\n"); _ = try expect(c, [250])
        try? c.write("QUIT\r\n")
    }
}
