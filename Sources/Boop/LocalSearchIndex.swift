import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct LocalSearchResult {
    let messageIDs: [String]
    let totalMatches: Int
    let elapsedMs: Double
    let indexedCount: Int
}

/// Off-main-thread SQLite FTS5 full-text search index over cached mail headers, bodies, and attachments.
/// Uses WAL mode with a dedicated read connection so live queries never block behind background indexing.
final class LocalSearchIndex: @unchecked Sendable {
    static let shared = LocalSearchIndex()
    static var testingDatabaseURL: URL?
    static let currentSchemaVersion: Int32 = 2

    private let writeQueue = DispatchQueue(label: "com.sharad.boop.fts5.write", qos: .utility)
    private let readQueue = DispatchQueue(label: "com.sharad.boop.fts5.read", qos: .userInitiated)
    private var db: OpaquePointer?
    private var readDB: OpaquePointer?
    private let dbURL: URL
    private let stateLock = NSLock()
    private var _indexedCount: Int = 0
    private var _backfillTotal: Int = 0
    private var _backfilling: Bool = false
    private var _lastFailure: StorageFailure?
    var lastFailure: StorageFailure? { stateLock.lock(); defer { stateLock.unlock() }; return _lastFailure }
    private func recordFailure(_ error: Error) {
        let failure = (error as? StorageFailure) ?? StorageFailure(.searchIndex, error: error)
        stateLock.lock(); _lastFailure = failure; stateLock.unlock()
        StorageDiagnostics.record(failure)
    }
    private static func closeConnection(_ handle: OpaquePointer?) {
        let result = sqlite3_close_v2(handle)
        if result != SQLITE_OK { StorageDiagnostics.record(StorageFailure(.searchIndex, code: Int(result))) }
    }
    private static func finishStatement(_ statement: OpaquePointer?) {
        // A failing finalize repeats the preceding step's error; keep its code
        // private and never print SQLite's potentially content-bearing errmsg.
        let result = sqlite3_finalize(statement)
        if result != SQLITE_OK { StorageDiagnostics.record(StorageFailure(.searchIndex, code: Int(result))) }
    }
    private func clearFailure() { stateLock.lock(); _lastFailure = nil; stateLock.unlock() }
    private func check(_ result: Int32, expected: Int32 = SQLITE_OK) throws {
        guard result == expected else { throw StorageFailure(.searchIndex, code: Int(result)) }
    }
    private func rollback(_ handle: OpaquePointer) {
        let result = sqlite3_exec(handle, "ROLLBACK;", nil, nil, nil)
        if result != SQLITE_OK { recordFailure(StorageFailure(.searchIndex, code: Int(result))) }
    }

    var indexedCount: Int { stateLock.lock(); defer { stateLock.unlock() }; return _indexedCount }
    var backfillProgress: (indexed: Int, total: Int, active: Bool) {
        stateLock.lock(); defer { stateLock.unlock() }
        return (_indexedCount, _backfillTotal, _backfilling)
    }

    init(dbURL: URL? = nil) {
        if let dbURL = dbURL ?? Self.testingDatabaseURL {
            self.dbURL = dbURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop")
            self.dbURL = dir.appendingPathComponent("search-index.sqlite")
            do { try PrivateFileStore.secureDirectory(dir) } catch { recordFailure(error) }
        }
        writeQueue.sync {
            do { try openAndMigrate() }
            catch { recordFailure(error) }
        }
    }

    deinit {
        if let readDB { Self.closeConnection(readDB) }
        if let db { Self.closeConnection(db) }
    }

    private func openAndMigrate() throws {
        let existed = FileManager.default.fileExists(atPath: dbURL.path)
        var handle: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let handle else {
            let result = handle.map { sqlite3_errcode($0) } ?? SQLITE_CANTOPEN
            if let handle { Self.closeConnection(handle) }
            throw StorageFailure(.searchIndex, code: Int(result))
        }
        db = handle
        try check(sqlite3_busy_timeout(handle, 3000))
        try exec(handle, "PRAGMA journal_mode=WAL;")
        try exec(handle, "PRAGMA synchronous=NORMAL;")
        try exec(handle, "PRAGMA temp_store=MEMORY;")
        try exec(handle, "PRAGMA cache_size=-24000;")

        let version = try scalarInt(handle, "PRAGMA user_version;")
        if version < 1 {
            try exec(handle, """
            CREATE TABLE IF NOT EXISTS messages_meta (
                id TEXT PRIMARY KEY,
                account_id TEXT NOT NULL,
                mailbox TEXT NOT NULL,
                role TEXT NOT NULL,
                uid INTEGER NOT NULL,
                date_ts REAL NOT NULL,
                is_read INTEGER NOT NULL,
                has_attachment INTEGER NOT NULL DEFAULT 0,
                category TEXT NOT NULL DEFAULT '',
                smart_labels TEXT NOT NULL DEFAULT '',
                from_addr TEXT NOT NULL DEFAULT '',
                from_name TEXT NOT NULL DEFAULT '',
                to_addr TEXT NOT NULL DEFAULT '',
                subject TEXT NOT NULL DEFAULT '',
                preview TEXT NOT NULL DEFAULT '',
                body_text TEXT NOT NULL DEFAULT '',
                attachment_names TEXT NOT NULL DEFAULT '',
                attachment_text TEXT NOT NULL DEFAULT ''
            );
            CREATE INDEX IF NOT EXISTS idx_meta_date ON messages_meta(date_ts DESC);
            CREATE INDEX IF NOT EXISTS idx_meta_account_role ON messages_meta(account_id, role, date_ts DESC);
            """)
        }
        if version < Self.currentSchemaVersion {
            if existed { try backUpBeforeMigration(handle, version: version) }
            var migrated = false
            defer { if !migrated { rollback(handle) } }
            // Schema v2: rowid-aligned FTS5 with prefix='1 2 3' for instant 1-char/2-char/3-char prefix queries
            // and O(log N) rowid deletes/joins instead of full FTS5 table scans.
            try exec(handle, """
            BEGIN TRANSACTION;
            DROP TABLE IF EXISTS messages_fts;
            CREATE VIRTUAL TABLE messages_fts USING fts5(
                subject,
                from_text,
                to_text,
                body_text,
                attachment_names,
                attachment_text,
                tokenize='unicode61 remove_diacritics 2',
                prefix='1 2 3'
            );
            INSERT INTO messages_fts(rowid, subject, from_text, to_text, body_text, attachment_names, attachment_text)
            SELECT rowid, subject, from_name || ' ' || from_addr, to_addr,
                   CASE WHEN length(body_text) > 0 THEN body_text ELSE preview END,
                   attachment_names, attachment_text
            FROM messages_meta;
            PRAGMA user_version = \(Self.currentSchemaVersion);
            COMMIT;
            """)
            migrated = true
        }
        let count = Int(try scalarInt(handle, "SELECT COUNT(*) FROM messages_meta;"))
        stateLock.lock(); _indexedCount = count; stateLock.unlock()

        // Open dedicated read-only connection for non-blocking concurrent searches under WAL mode.
        var rHandle: OpaquePointer?
        if sqlite3_open_v2(dbURL.path, &rHandle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
           let rHandle {
            readDB = rHandle
            try check(sqlite3_busy_timeout(rHandle, 3000))
            try exec(rHandle, "PRAGMA temp_store=MEMORY;")
            try exec(rHandle, "PRAGMA cache_size=-16000;")
            readDB = rHandle
        } else {
            let result = rHandle.map { sqlite3_errcode($0) } ?? SQLITE_CANTOPEN
            if let rHandle { Self.closeConnection(rHandle) }
            throw StorageFailure(.searchIndex, code: Int(result))
        }
    }

    private func backUpBeforeMigration(_ source: OpaquePointer, version: Int64) throws {
        let backupURL = dbURL.deletingLastPathComponent().appendingPathComponent(dbURL.lastPathComponent + ".before-v\(version)-\(UUID().uuidString).sqlite")
        // VACUUM INTO produces a consistent standalone SQLite snapshot, rather
        // than a raw WAL-mode file copy requiring its original sidecars.
        var statement: OpaquePointer?
        defer { Self.finishStatement(statement) }
        try check(sqlite3_prepare_v2(source, "VACUUM INTO ?;", -1, &statement, nil))
        try bindText(statement, 1, backupURL.path)
        try check(sqlite3_step(statement), expected: SQLITE_DONE)
        let file = try FileHandle(forWritingTo: backupURL)
        do { try file.synchronize(); try file.close() }
        catch { try? file.close(); throw error }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
        try PrivateFileStore.syncDirectory(backupURL.deletingLastPathComponent())
    }

    private func exec(_ handle: OpaquePointer?, _ sql: String) throws {
        guard let handle else { throw StorageFailure(.searchIndex, code: Int(SQLITE_MISUSE)) }
        try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    private func scalarInt(_ handle: OpaquePointer?, _ sql: String) throws -> Int64 {
        guard let handle else { throw StorageFailure(.searchIndex, code: Int(SQLITE_MISUSE)) }
        var stmt: OpaquePointer?
        defer { Self.finishStatement(stmt) }
        try check(sqlite3_prepare_v2(handle, sql, -1, &stmt, nil))
        try check(sqlite3_step(stmt), expected: SQLITE_ROW)
        return sqlite3_column_int64(stmt, 0)
    }

    /// Indexes a batch of messages asynchronously off the main thread.
    func indexBatch(_ messages: [MailMessage], onProgress: ((Int, Int) -> Void)? = nil) {
        guard !messages.isEmpty else { return }
        writeQueue.async { [weak self] in
            self?.upsertBatchSync(messages, onProgress: onProgress)
        }
    }

    /// Synchronous batch upsert (used on background queue and in tests).
    func upsertBatchSync(_ messages: [MailMessage], onProgress: ((Int, Int) -> Void)? = nil) {
        guard !messages.isEmpty else { return }
        do { try writeHeaders(messages, onProgress: onProgress); clearFailure() }
        catch { recordFailure(error) }
    }

    private func writeHeaders(_ messages: [MailMessage], onProgress: ((Int, Int) -> Void)?) throws {
        guard !messages.isEmpty else { return }
        guard let db else { throw StorageFailure(.searchIndex, code: Int(SQLITE_CANTOPEN)) }
        defer { stateLock.lock(); _backfilling = false; stateLock.unlock() }
        stateLock.lock()
        _backfilling = true
        _backfillTotal = max(_backfillTotal, messages.count)
        stateLock.unlock()

        let chunkSize = 1500
        let upsertMetaSQL = """
        INSERT INTO messages_meta (id, account_id, mailbox, role, uid, date_ts, is_read, has_attachment, category, smart_labels, from_addr, from_name, to_addr, subject, preview, body_text, attachment_names, attachment_text)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '', '', '')
        ON CONFLICT(id) DO UPDATE SET
            is_read=excluded.is_read,
            category=excluded.category,
            smart_labels=excluded.smart_labels,
            date_ts=excluded.date_ts,
            preview=CASE WHEN length(excluded.preview) > length(messages_meta.preview) THEN excluded.preview ELSE messages_meta.preview END;
        """
        let lookupRowSQL = "SELECT rowid, body_text, attachment_names, attachment_text FROM messages_meta WHERE id = ?;"
        let delFtsSQL = "DELETE FROM messages_fts WHERE rowid = ?;"
        let insFtsSQL = "INSERT INTO messages_fts (rowid, subject, from_text, to_text, body_text, attachment_names, attachment_text) VALUES (?, ?, ?, ?, ?, ?, ?);"

        var metaStmt: OpaquePointer?
        var rowStmt: OpaquePointer?
        var delStmt: OpaquePointer?
        var insStmt: OpaquePointer?
        defer { Self.finishStatement(metaStmt); Self.finishStatement(rowStmt); Self.finishStatement(delStmt); Self.finishStatement(insStmt) }
        try check(sqlite3_prepare_v2(db, upsertMetaSQL, -1, &metaStmt, nil))
        try check(sqlite3_prepare_v2(db, lookupRowSQL, -1, &rowStmt, nil))
        try check(sqlite3_prepare_v2(db, delFtsSQL, -1, &delStmt, nil))
        try check(sqlite3_prepare_v2(db, insFtsSQL, -1, &insStmt, nil))

        var processed = 0
        for start in stride(from: 0, to: messages.count, by: chunkSize) {
            let interval = PerfTelemetry.shared.beginInterval("IndexChunk")
            defer { PerfTelemetry.shared.endInterval("IndexChunk", interval) }
            let slice = messages[start..<min(start + chunkSize, messages.count)]
            try exec(db, "BEGIN TRANSACTION;")
            var committed = false
            defer { if !committed { rollback(db) } }
            for m in slice {
                let msgID = m.id
                let category = MailClassification.decide(m).category.rawValue
                let labels = MailClassification.smartLabels(for: m).map(\.rawValue).joined(separator: ",")
                let ts = m.date?.timeIntervalSince1970 ?? 0
                let fromText = "\(m.sender) \(m.fromAddr)"
                let toText = m.toAddresses ?? ""

                try check(sqlite3_reset(metaStmt))
                try bindText(metaStmt, 1, msgID)
                try bindText(metaStmt, 2, m.accountID.uuidString)
                try bindText(metaStmt, 3, m.mailbox)
                try bindText(metaStmt, 4, m.role.rawValue)
                try check(sqlite3_bind_int64(metaStmt, 5, Int64(m.uid)))
                try check(sqlite3_bind_double(metaStmt, 6, ts))
                try check(sqlite3_bind_int(metaStmt, 7, m.isRead ? 1 : 0))
                try check(sqlite3_bind_int(metaStmt, 8, 0))
                try bindText(metaStmt, 9, category)
                try bindText(metaStmt, 10, labels)
                try bindText(metaStmt, 11, m.fromAddr.lowercased())
                try bindText(metaStmt, 12, m.sender)
                try bindText(metaStmt, 13, toText)
                try bindText(metaStmt, 14, m.subject)
                try bindText(metaStmt, 15, m.preview)
                try check(sqlite3_step(metaStmt), expected: SQLITE_DONE)

                try check(sqlite3_reset(rowStmt))
                try bindText(rowStmt, 1, msgID)
                try check(sqlite3_step(rowStmt), expected: SQLITE_ROW)
                let rowID = sqlite3_column_int64(rowStmt, 0)
                let storedBody = colText(rowStmt, 1)
                let storedAttNames = colText(rowStmt, 2)
                let storedAttText = colText(rowStmt, 3)

                try check(sqlite3_reset(delStmt))
                try check(sqlite3_bind_int64(delStmt, 1, rowID))
                try check(sqlite3_step(delStmt), expected: SQLITE_DONE)

                try check(sqlite3_reset(insStmt))
                try check(sqlite3_bind_int64(insStmt, 1, rowID))
                try bindText(insStmt, 2, m.subject)
                try bindText(insStmt, 3, fromText)
                try bindText(insStmt, 4, toText)
                try bindText(insStmt, 5, storedBody.isEmpty ? m.preview : storedBody)
                try bindText(insStmt, 6, storedAttNames)
                try bindText(insStmt, 7, storedAttText)
                try check(sqlite3_step(insStmt), expected: SQLITE_DONE)
            }
            try exec(db, "COMMIT;")
            committed = true
            processed += slice.count
            let totalNow = Int(try scalarInt(db, "SELECT COUNT(*) FROM messages_meta;"))
            stateLock.lock(); _indexedCount = totalNow; stateLock.unlock()
            onProgress?(processed, messages.count)
        }

        stateLock.lock(); _backfilling = false; stateLock.unlock()
    }

    /// Remove both index representations before accepting UIDs from a new epoch.
    func invalidateMailbox(accountID: UUID, mailbox: String, removeBodies: (Set<String>) throws -> Void) throws {
        do {
            try writeQueue.sync {
                guard let db else { throw MailError("Mail search index could not be opened.") }
                func run(_ sql: String) throws {
                    try check(sqlite3_exec(db, sql, nil, nil, nil))
                }
                func prepare(_ sql: String) throws -> OpaquePointer {
                    var statement: OpaquePointer?
                    let result = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
                    guard result == SQLITE_OK, let statement else {
                        Self.finishStatement(statement)
                        throw StorageFailure(.searchIndex, code: Int(result == SQLITE_OK ? SQLITE_MISUSE : result))
                    }
                    do {
                        try bindText(statement, 1, accountID.uuidString)
                        try bindText(statement, 2, mailbox)
                        return statement
                    } catch { Self.finishStatement(statement); throw error }
                }

                try run("BEGIN IMMEDIATE;")
                do {
                    let lookup = try prepare("SELECT id FROM messages_meta WHERE account_id=? AND mailbox=?;")
                    defer { Self.finishStatement(lookup) }
                    var ids = Set<String>()
                    var step = sqlite3_step(lookup)
                    while step == SQLITE_ROW {
                        ids.insert(colText(lookup, 0))
                        step = sqlite3_step(lookup)
                    }
                    try check(step, expected: SQLITE_DONE)
                    try removeBodies(ids)
                    for sql in [
                        "DELETE FROM messages_fts WHERE rowid IN (SELECT rowid FROM messages_meta WHERE account_id=? AND mailbox=?);",
                        "DELETE FROM messages_meta WHERE account_id=? AND mailbox=?;"
                    ] {
                        let statement = try prepare(sql)
                        defer { Self.finishStatement(statement) }
                        try check(sqlite3_step(statement), expected: SQLITE_DONE)
                    }
                    try run("COMMIT;")
                    let count = Int(try scalarInt(db, "SELECT COUNT(*) FROM messages_meta;"))
                    stateLock.lock()
                    _indexedCount = count
                    stateLock.unlock()
                } catch {
                    rollback(db)
                    throw error
                }
            }
        } catch { recordFailure(error); throw error }
    }

    /// Updates body text and attachment filenames/text for an already-indexed message.
    func indexBodyAndAttachments(id: String, bodyText: String, attachmentNames: [String] = [], attachmentText: String = "") {
        let names = attachmentNames.joined(separator: " ")
        let hasAtt = !attachmentNames.isEmpty ? 1 : 0
        let clippedBody = String(bodyText.prefix(24_000))
        let clippedAtt = String(attachmentText.prefix(24_000))
        writeQueue.async { [weak self] in
            self?.updateBodySync(id: id, bodyText: clippedBody, hasAttachment: hasAtt, attachmentNames: names, attachmentText: clippedAtt)
        }
    }

    func updateBodySync(id: String, bodyText: String, hasAttachment: Int, attachmentNames: String, attachmentText: String) {
        do { try writeBody(id: id, bodyText: bodyText, hasAttachment: hasAttachment, attachmentNames: attachmentNames, attachmentText: attachmentText) }
        catch { recordFailure(error) }
    }

    private func writeBody(id: String, bodyText: String, hasAttachment: Int, attachmentNames: String, attachmentText: String) throws {
        guard let db else { throw StorageFailure(.searchIndex, code: Int(SQLITE_CANTOPEN)) }
        try exec(db, "BEGIN TRANSACTION;")
        var committed = false
        defer { if !committed { rollback(db) } }
        var upd: OpaquePointer?
        defer { Self.finishStatement(upd) }
        try check(sqlite3_prepare_v2(db, "UPDATE messages_meta SET body_text=?, has_attachment=MAX(has_attachment, ?), attachment_names=CASE WHEN length(?)>0 THEN ? ELSE attachment_names END, attachment_text=CASE WHEN length(?)>0 THEN ? ELSE attachment_text END WHERE id=?;", -1, &upd, nil))
        do {
            try bindText(upd, 1, bodyText)
            try check(sqlite3_bind_int(upd, 2, Int32(hasAttachment)))
            try bindText(upd, 3, attachmentNames)
            try bindText(upd, 4, attachmentNames)
            try bindText(upd, 5, attachmentText)
            try bindText(upd, 6, attachmentText)
            try bindText(upd, 7, id)
            try check(sqlite3_step(upd), expected: SQLITE_DONE)
        }
        Self.finishStatement(upd); upd = nil

        var fetch: OpaquePointer?
        defer { Self.finishStatement(fetch) }
        var rowID: Int64?
        var subject = "", fromText = "", toText = "", attNames = attachmentNames, attText = attachmentText
        try check(sqlite3_prepare_v2(db, "SELECT rowid, subject, from_name || ' ' || from_addr, to_addr, attachment_names, attachment_text FROM messages_meta WHERE id=?;", -1, &fetch, nil))
        do {
            try bindText(fetch, 1, id)
            let fetched = sqlite3_step(fetch)
            guard fetched == SQLITE_ROW || fetched == SQLITE_DONE else { throw StorageFailure(.searchIndex, code: Int(fetched)) }
            if fetched == SQLITE_ROW {
                rowID = sqlite3_column_int64(fetch, 0)
                subject = colText(fetch, 1)
                fromText = colText(fetch, 2)
                toText = colText(fetch, 3)
                attNames = colText(fetch, 4)
                attText = colText(fetch, 5)
            }
        }
        Self.finishStatement(fetch); fetch = nil

        if let rowID {
            var del: OpaquePointer?
            defer { Self.finishStatement(del) }
            try check(sqlite3_prepare_v2(db, "DELETE FROM messages_fts WHERE rowid=?;", -1, &del, nil))
            do {
                try check(sqlite3_bind_int64(del, 1, rowID))
                try check(sqlite3_step(del), expected: SQLITE_DONE)
            }
            Self.finishStatement(del); del = nil

            var ins: OpaquePointer?
            defer { Self.finishStatement(ins) }
            try check(sqlite3_prepare_v2(db, "INSERT INTO messages_fts (rowid, subject, from_text, to_text, body_text, attachment_names, attachment_text) VALUES (?, ?, ?, ?, ?, ?, ?);", -1, &ins, nil))
            do {
                try check(sqlite3_bind_int64(ins, 1, rowID))
                try bindText(ins, 2, subject)
                try bindText(ins, 3, fromText)
                try bindText(ins, 4, toText)
                try bindText(ins, 5, bodyText)
                try bindText(ins, 6, attNames)
                try bindText(ins, 7, attText)
                try check(sqlite3_step(ins), expected: SQLITE_DONE)
            }
            Self.finishStatement(ins); ins = nil
        }
        try exec(db, "COMMIT;")
        committed = true
    }

    /// Executes a local FTS5 + metadata search off the main thread on the dedicated read connection.
    func search(query: String, accountID: UUID? = nil, folder: String? = nil,
                smartLabel: SmartLabel? = nil, category: MailCategory? = nil,
                unreadOnly: Bool = false, limit: Int = 100) async -> LocalSearchResult {
        await withCheckedContinuation { cont in
            readQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: LocalSearchResult(messageIDs: [], totalMatches: 0, elapsedMs: 0, indexedCount: 0))
                    return
                }
                cont.resume(returning: self.searchSync(query: query, accountID: accountID, folder: folder, smartLabel: smartLabel, category: category, unreadOnly: unreadOnly, limit: limit))
            }
        }
    }

    func searchSync(query: String, accountID: UUID? = nil, folder: String? = nil,
                    smartLabel: SmartLabel? = nil, category: MailCategory? = nil,
                    unreadOnly: Bool = false, limit: Int = 100) -> LocalSearchResult {
        do {
            return try querySync(query: query, accountID: accountID, folder: folder, smartLabel: smartLabel, category: category, unreadOnly: unreadOnly, limit: limit)
        } catch {
            recordFailure(error)
            return LocalSearchResult(messageIDs: [], totalMatches: 0, elapsedMs: 0, indexedCount: indexedCount)
        }
    }

    private func querySync(query: String, accountID: UUID? = nil, folder: String? = nil,
                    smartLabel: SmartLabel? = nil, category: MailCategory? = nil,
                    unreadOnly: Bool = false, limit: Int = 100) throws -> LocalSearchResult {
        let interval = PerfTelemetry.shared.beginInterval("IndexSearch")
        defer { PerfTelemetry.shared.endInterval("IndexSearch", interval) }
        let start = CFAbsoluteTimeGetCurrent()
        guard let handle = readDB else { throw StorageFailure(.searchIndex, code: Int(SQLITE_CANTOPEN)) }

        let parsed = parseQuery(query)
        var whereClauses: [String] = []
        var bindings: [Any] = []
        var useFTS = false

        var ftsParts: [String] = []
        if !parsed.freeTerms.isEmpty {
            ftsParts.append(parsed.freeTerms.map { ftsToken($0) }.joined(separator: " AND "))
        }
        if let f = parsed.from { ftsParts.append("from_text:\(ftsToken(f))") }
        if let t = parsed.to { ftsParts.append("to_text:\(ftsToken(t))") }
        if let s = parsed.subject { ftsParts.append("subject:\(ftsToken(s))") }
        if let b = parsed.body { ftsParts.append("(body_text:\(ftsToken(b)) OR attachment_text:\(ftsToken(b)))") }

        let ftsQuery = ftsParts.joined(separator: " AND ")
        if !ftsQuery.isEmpty {
            useFTS = true
            whereClauses.append("messages_fts MATCH ?")
            bindings.append(ftsQuery)
        }

        if let accountID {
            whereClauses.append("m.account_id = ?")
            bindings.append(accountID.uuidString)
        }
        if let folder, !folder.isEmpty, folder.lowercased() != "all" {
            let lower = folder.lowercased()
            if ["inbox", "sent", "drafts", "archive", "junk", "trash"].contains(lower) {
                whereClauses.append("m.role = ?")
                bindings.append(lower)
            } else {
                whereClauses.append("lower(m.mailbox) = ?")
                bindings.append(lower)
            }
        }
        let effectiveLabel = smartLabel ?? parsed.smartLabel
        if let effectiveLabel {
            whereClauses.append("instr(',' || m.smart_labels || ',', ?) > 0")
            bindings.append(",\(effectiveLabel.rawValue),")
        }
        let effectiveCategory = category ?? parsed.category
        if let effectiveCategory {
            whereClauses.append("m.category = ?")
            bindings.append(effectiveCategory.rawValue)
        }
        if unreadOnly {
            whereClauses.append("m.is_read = 0")
        }
        if parsed.hasAttachment {
            whereClauses.append("(m.has_attachment = 1 OR length(m.attachment_names) > 0)")
        }
        if let after = parsed.after {
            whereClauses.append("m.date_ts >= ?")
            bindings.append(after.timeIntervalSince1970)
        }
        if let before = parsed.before {
            whereClauses.append("m.date_ts < ?")
            bindings.append(before.timeIntervalSince1970)
        }

        let fromSQL = useFTS
            ? "FROM messages_fts JOIN messages_meta m ON m.rowid = messages_fts.rowid"
            : "FROM messages_meta m"
        let whereSQL = whereClauses.isEmpty ? "" : "WHERE " + whereClauses.joined(separator: " AND ")
        let sql = "SELECT m.id \(fromSQL) \(whereSQL) ORDER BY m.date_ts DESC LIMIT ?;"

        var stmt: OpaquePointer?
        var ids: [String] = []
        ids.reserveCapacity(min(limit, 256))
        defer { Self.finishStatement(stmt) }
        try check(sqlite3_prepare_v2(handle, sql, -1, &stmt, nil))
        do {
            for (idx, val) in bindings.enumerated() {
                let pos = Int32(idx + 1)
                if let str = val as? String { try bindText(stmt, pos, str) }
                else if let dbl = val as? Double { try check(sqlite3_bind_double(stmt, pos, dbl)) }
                else if let intVal = val as? Int { try check(sqlite3_bind_int64(stmt, pos, Int64(intVal))) }
            }
            try check(sqlite3_bind_int(stmt, Int32(bindings.count + 1), Int32(max(1, limit))))
            var result = sqlite3_step(stmt)
            while result == SQLITE_ROW {
                ids.append(colText(stmt, 0))
                result = sqlite3_step(stmt)
            }
            try check(result, expected: SQLITE_DONE)
        }

        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        PerfTelemetry.shared.recordSearch(kind: "local", ms: ms, hits: ids.count, queryLength: query.count)
        return LocalSearchResult(messageIDs: ids, totalMatches: ids.count, elapsedMs: ms, indexedCount: indexedCount)
    }

    private struct ParsedLocalQuery {
        var freeTerms: [String] = []
        var from: String?
        var to: String?
        var subject: String?
        var body: String?
        var after: Date?
        var before: Date?
        var hasAttachment = false
        var smartLabel: SmartLabel?
        var category: MailCategory?
    }

    private static let dateParserLock = NSLock()
    private static let dateParser: DateFormatter = {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static func parseYMD(_ s: String) -> Date? {
        dateParserLock.lock()
        defer { dateParserLock.unlock() }
        return dateParser.date(from: s)
    }

    private func parseQuery(_ raw: String) -> ParsedLocalQuery {
        var result = ParsedLocalQuery()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "all" else { return result }

        // Tokenize respecting double quotes
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in trimmed {
            if ch == "\"" { inQuotes.toggle(); continue }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }

        for tok in tokens {
            let lower = tok.lowercased()
            if lower.hasPrefix("from:") { result.from = String(tok.dropFirst(5)) }
            else if lower.hasPrefix("to:") { result.to = String(tok.dropFirst(3)) }
            else if lower.hasPrefix("subject:") { result.subject = String(tok.dropFirst(8)) }
            else if lower.hasPrefix("body:") { result.body = String(tok.dropFirst(5)) }
            else if lower.hasPrefix("after:") { result.after = Self.parseYMD(String(tok.dropFirst(6))) }
            else if lower.hasPrefix("before:") { result.before = Self.parseYMD(String(tok.dropFirst(7))) }
            else if lower == "has:attachment" { result.hasAttachment = true }
            else if lower.hasPrefix("smart_label:") || lower.hasPrefix("label:") {
                let val = lower.split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
                result.smartLabel = SmartLabel.allCases.first { $0.rawValue.lowercased() == val || $0.title.lowercased().replacingOccurrences(of: " ", with: "") == val.replacingOccurrences(of: " ", with: "") }
            } else if lower.hasPrefix("category:") {
                let val = String(lower.dropFirst(9))
                result.category = MailCategory(rawValue: val)
            } else {
                result.freeTerms.append(tok)
            }
        }
        return result
    }

    private func ftsToken(_ raw: String) -> String {
        let cleaned = raw.replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "\"\"" }
        return "\"\(cleaned)\"*"
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ text: String) throws {
        try check(sqlite3_bind_text(stmt, index, text, -1, SQLITE_TRANSIENT_DESTRUCTOR))
    }

    private func colText(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cstr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cstr)
    }

    static func storageFailureTest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-index-failure-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(root)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("index.sqlite")
        let index = LocalSearchIndex(dbURL: path)
        guard let handle = index.db else { throw MailError("Fixture index failed to open") }
        let account = UUID()
        let first = MailMessage(accountID: account, uid: 1, mailbox: "INBOX", role: .inbox, fromName: "Fixture", fromAddr: "fixture@example.test", subject: "Fixture", date: Date(), isRead: false, messageID: "<1@example.test>", preview: "Fixture")
        var second = first; second.uid = 2
        var third = first; third.uid = 3
        index.upsertBatchSync([first])
        try index.exec(handle, "PRAGMA query_only=ON;")
        index.upsertBatchSync([second])
        guard index.lastFailure?.code == Int(SQLITE_READONLY), index.indexedCount == 1 else {
            throw MailError("Read-only index write did not surface failure")
        }
        index.updateBodySync(id: first.id, bodyText: "mustnotpersist", hasAttachment: 0, attachmentNames: "", attachmentText: "")
        guard index.lastFailure?.code == Int(SQLITE_READONLY), index.searchSync(query: "mustnotpersist").messageIDs.isEmpty else {
            throw MailError("Failed body update changed index data")
        }
        try index.exec(handle, "PRAGMA query_only=OFF;")
        try index.exec(handle, "CREATE TRIGGER fixture_failure BEFORE INSERT ON messages_meta WHEN NEW.uid=3 BEGIN SELECT RAISE(ABORT, 'fixture'); END;")
        index.upsertBatchSync([second, third])
        guard index.lastFailure?.code == Int(SQLITE_CONSTRAINT),
              try index.scalarInt(handle, "SELECT COUNT(*) FROM messages_meta;") == 1,
              try index.scalarInt(handle, "SELECT COUNT(*) FROM messages_fts;") == 1, index.indexedCount == 1 else {
            throw MailError("Partially failed index batch was committed")
        }
        try index.exec(handle, "DROP TRIGGER fixture_failure;")
        index.upsertBatchSync([second, third])
        guard index.lastFailure == nil, index.indexedCount == 3 else { throw MailError("Index did not recover on retry") }
        try index.exec(handle, "PRAGMA user_version=1;")
        let upgraded = LocalSearchIndex(dbURL: path)
        let backups = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains(".before-v1-") && $0.pathExtension == "sqlite" }
        guard upgraded.lastFailure == nil, upgraded.searchSync(query: "", limit: 10).messageIDs.count == 3, backups.count == 1 else {
            throw MailError("Index migration lost rows or its backup")
        }
        let recoveryDirectory = root.appendingPathComponent("standalone")
        try PrivateFileStore.secureDirectory(recoveryDirectory)
        let recoveryFile = recoveryDirectory.appendingPathComponent("recovery.sqlite")
        try FileManager.default.copyItem(at: backups[0], to: recoveryFile)
        var backup: OpaquePointer?
        try index.check(sqlite3_open_v2(recoveryFile.path, &backup, SQLITE_OPEN_READONLY, nil))
        defer { Self.closeConnection(backup) }
        guard try index.scalarInt(backup, "PRAGMA user_version;") == 1,
              try index.scalarInt(backup, "SELECT COUNT(*) FROM messages_meta;") == 3 else { throw MailError("Index backup was not the previous generation") }
        let blocker = root.appendingPathComponent("blocker")
        try Data("fixture".utf8).write(to: blocker)
        let failedOpen = LocalSearchIndex(dbURL: blocker.appendingPathComponent("index.sqlite"))
        guard failedOpen.lastFailure != nil else { throw MailError("Index open failure was silent") }
        print("Index open/write failures, rollback, recovery and migration backup passed")
    }

    static func selfTest() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-fts-test-\(UUID().uuidString).sqlite")
        defer {
            try? FileManager.default.removeItem(at: tmp)
            try? FileManager.default.removeItem(atPath: tmp.path + "-wal")
            try? FileManager.default.removeItem(atPath: tmp.path + "-shm")
        }
        let idx = LocalSearchIndex(dbURL: tmp)
        let acc = UUID()
        let now = Date()
        let yesterday = now.addingTimeInterval(-86_400)
        let m1 = MailMessage(accountID: acc, uid: 1, mailbox: "INBOX", role: .inbox, fromName: "Stripe Billing", fromAddr: "billing@stripe.com", subject: "Your invoice #9012 is ready", date: now, isRead: false, messageID: "<inv1>", preview: "Amount paid $128.00", toAddresses: "me@example.com")
        let m2 = MailMessage(accountID: acc, uid: 2, mailbox: "INBOX", role: .inbox, fromName: "Air India", fromAddr: "tickets@airindia.com", subject: "Boarding Pass for AI-302", date: yesterday, isRead: true, messageID: "<flt2>", preview: "PNR ABC123", toAddresses: "me@example.com")
        idx.upsertBatchSync([m1, m2])
        idx.updateBodySync(id: m1.id, bodyText: "Full receipt text for Acme Corp", hasAttachment: 1, attachmentNames: "invoice-9012.pdf", attachmentText: "PDF line item: Cloud Hosting $128.00")

        let r1 = idx.searchSync(query: "from:stripe invoice")
        guard r1.messageIDs == [m1.id] else { throw MailError("FTS from:+keyword failed: \(r1.messageIDs)") }
        let r2 = idx.searchSync(query: "has:attachment Hosting")
        guard r2.messageIDs == [m1.id] else { throw MailError("FTS attachment text failed: \(r2.messageIDs)") }
        let r3 = idx.searchSync(query: "", smartLabel: .travel)
        guard r3.messageIDs == [m2.id] else { throw MailError("FTS smart_label filter failed: \(r3.messageIDs)") }
        let r4 = idx.searchSync(query: "", unreadOnly: true)
        guard r4.messageIDs == [m1.id] else { throw MailError("FTS unreadOnly failed: \(r4.messageIDs)") }
        // Re-upserting headers must preserve already-indexed body and attachment text in FTS5.
        idx.upsertBatchSync([m1])
        let r5 = idx.searchSync(query: "Acme")
        guard r5.messageIDs == [m1.id] else { throw MailError("FTS body preserved across header re-upsert failed: \(r5.messageIDs)") }
        // Single-character prefix query must match using prefix='1 2 3'.
        let r6 = idx.searchSync(query: "s")
        guard r6.messageIDs.contains(m1.id) else { throw MailError("FTS 1-char prefix failed: \(r6.messageIDs)") }
        // Two independently opened writers replay the same account/mailbox/UID.
        let secondWriter = LocalSearchIndex(dbURL: tmp)
        DispatchQueue.concurrentPerform(iterations: 2) { writer in
            let target = writer == 0 ? idx : secondWriter
            for _ in 0..<5 { target.upsertBatchSync([m1, m2, m1]) }
        }
        guard let db = idx.db,
              try idx.scalarInt(db, "SELECT COUNT(*) FROM messages_meta;") == 2,
              try idx.scalarInt(db, "SELECT COUNT(*) FROM messages_fts;") == 2,
              try idx.scalarInt(db, "SELECT COUNT(*) FROM (SELECT account_id, mailbox, uid FROM messages_meta GROUP BY account_id, mailbox, uid HAVING COUNT(*) > 1);") == 0 else {
            throw MailError("Duplicate replay or concurrent index writers produced duplicate rows")
        }
        print("Index duplicate replay and two-writer fixture OK")
        print("LocalSearchIndex FTS5 OK (search took \(String(format: "%.2f", r1.elapsedMs))ms, 1-char took \(String(format: "%.2f", r6.elapsedMs))ms)")
    }
}
