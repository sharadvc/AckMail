import CryptoKit
import Darwin
import Foundation

/// Encrypted, account-scoped receipts. A prepared record is durable before an
/// effect starts and remains ambiguous after a crash until explicitly resolved.
final class AssistantReceiptStore {
    enum State: String, Codable { case prepared, queued, delivered, completed, refused, uncertain }
    enum Failure: Error { case duplicate, invalid, unencrypted, scopeMismatch, missing }
    struct Receipt: Codable {
        let id: UUID
        let accountID: UUID
        let runID: UUID
        let tool: String
        let argumentsHash: String
        let idempotencyKey: String
        let createdAt: Date
        var updatedAt: Date
        var state: State
        var outcome: String?
        var affectedIDs: [String] = []
    }
    struct Run: Codable {
        let id: UUID
        let conversationID: UUID?
        let request: String?
        let scopeIDs: [UUID]?
        let startedAt: Date
        var endedAt: Date?
        var interrupted: Bool
        var reviewed: Bool = false
    }
    private struct Ledger: Codable {
        let version: Int
        let accountID: UUID
        var receipts: [Receipt]
        var runs: [Run]
    }
    private static let lock = NSLock()
    private let directory: URL
    private let overrideKeyData: Data?
    private let maxFileBytes: Int
    init(directory: URL, overrideKeyData: Data? = nil, maxFileBytes: Int = 10_000_000) {
        self.directory = directory
        self.overrideKeyData = overrideKeyData
        self.maxFileBytes = maxFileBytes
    }
    static func idempotencyKey(tool: String, arguments: [String: Any]) -> String? {
        var normalized = arguments
        // The ledger is already scoped to the resolved account, so aliases or
        // email casing must not create a second identity for the same action.
        normalized.removeValue(forKey: "account")
        if let recipients = normalized["to"] as? String {
            normalized["to"] = recipients.split(whereSeparator: { ",;".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.sorted().joined(
                    separator: ",")
        }
        if let text = normalized["scheduled_at"] as? String,
            let date = ISO8601DateFormatter().date(from: text)
        {
            normalized["scheduled_at"] = ISO8601DateFormatter().string(from: date)
        }
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: ["tool": tool, "arguments": normalized], options: [.sortedKeys])
        else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    func fileURL(accountID: UUID) -> URL {
        directory.appendingPathComponent(accountID.uuidString.lowercased() + ".receipts")
    }
    private func withAccountLock<T>(_ accountID: UUID, _ body: () throws -> T) throws -> T {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        try PrivateFileStore.secureDirectory(directory)
        let path = directory.appendingPathComponent(accountID.uuidString.lowercased() + ".lock").path
        let fd = Darwin.open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw Failure.invalid }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid(),
            flock(fd, LOCK_EX) == 0
        else { throw Failure.invalid }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
    private func load(_ accountID: UUID) throws -> Ledger {
        let url = fileURL(accountID: accountID)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return Ledger(version: 1, accountID: accountID, receipts: [], runs: [])
        }
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxFileBytes else { throw Failure.invalid }
        let data = try Data(contentsOf: url)
        guard data.count <= maxFileBytes else { throw Failure.invalid }
        let decoded = try EncryptedHistoryStore.decrypt(data, overrideKeyData: overrideKeyData)
        guard !decoded.wasPlaintext else { throw Failure.unencrypted }
        let ledger = try JSONDecoder().decode(Ledger.self, from: decoded.plaintext)
        guard ledger.version == 1, ledger.accountID == accountID,
            ledger.receipts.allSatisfy({ $0.accountID == accountID }),
            Set(ledger.receipts.map(\.id)).count == ledger.receipts.count
        else { throw Failure.scopeMismatch }
        return ledger
    }
    private func save(_ ledger: Ledger) throws {
        let plaintext = try JSONEncoder().encode(ledger)
        let encrypted = try EncryptedHistoryStore.encrypt(plaintext, overrideKeyData: overrideKeyData)
        guard encrypted.count <= maxFileBytes else { throw Failure.invalid }
        try PrivateFileStore.writeAtomically(encrypted, to: fileURL(accountID: ledger.accountID))
    }
    func receipts(accountID: UUID) throws -> [Receipt] {
        try withAccountLock(accountID) { try load(accountID).receipts }
    }
    func runs(accountID: UUID) throws -> [Run] {
        try withAccountLock(accountID) { try load(accountID).runs }
    }
    func startRun(accountID: UUID, runID: UUID, conversationID: UUID, request: String, scopeIDs: [UUID], now: Date = Date()) throws {
        guard request.utf8.count <= 128_000, scopeIDs.contains(accountID), Set(scopeIDs).count == scopeIDs.count else { throw Failure.invalid }
        try withAccountLock(accountID) {
            var ledger = try load(accountID)
            guard !ledger.runs.contains(where: { $0.id == runID }) else { throw Failure.invalid }
            ledger.runs.append(Run(id: runID, conversationID: conversationID, request: request, scopeIDs: scopeIDs, startedAt: now, endedAt: nil, interrupted: false))
            try save(ledger)
        }
    }
    func prepare(
        accountID: UUID, runID: UUID, conversationID: UUID? = nil, tool: String, argumentsHash: String,
        idempotencyKey: String, now: Date = Date()
    ) throws -> Receipt {
        guard !tool.isEmpty, !argumentsHash.isEmpty, !idempotencyKey.isEmpty,
            tool.utf8.count <= 128, argumentsHash.utf8.count <= 128, idempotencyKey.utf8.count <= 128
        else { throw Failure.invalid }
        return try withAccountLock(accountID) {
            var ledger = try load(accountID)
            guard
                !ledger.receipts.contains(where: {
                    $0.idempotencyKey == idempotencyKey && $0.state != .refused
                })
            else { throw Failure.duplicate }
            if let existing = ledger.runs.first(where: { $0.id == runID }) {
                guard existing.endedAt == nil, existing.conversationID == conversationID else {
                    throw Failure.invalid
                }
            } else {
                ledger.runs.append(
          Run(
            id: runID, conversationID: conversationID, request: nil, scopeIDs: nil, startedAt: now, endedAt: nil,
                        interrupted: false))
            }
            let receipt = Receipt(
                id: UUID(), accountID: accountID, runID: runID, tool: tool, argumentsHash: argumentsHash,
                idempotencyKey: idempotencyKey, createdAt: now, updatedAt: now, state: .prepared,
                outcome: nil)
            ledger.receipts.append(receipt)
            try save(ledger)
            return receipt
        }
    }
    func endRun(accountID: UUID, runID: UUID, interrupted: Bool, now: Date = Date()) throws {
        try withAccountLock(accountID) {
            var ledger = try load(accountID)
            guard let index = ledger.runs.firstIndex(where: { $0.id == runID }),
                ledger.runs[index].endedAt == nil
            else { return }
            ledger.runs[index].endedAt = now
            ledger.runs[index].interrupted = interrupted
            try save(ledger)
        }
    }
    func markReviewed(accountID: UUID, runID: UUID) throws {
        try withAccountLock(accountID) {
            var ledger = try load(accountID)
            guard let index = ledger.runs.firstIndex(where: { $0.id == runID }) else { return }
            ledger.runs[index].reviewed = true
            try save(ledger)
        }
    }
    func finish(
        accountID: UUID, id: UUID, state: State, outcome: String, affectedIDs: [String] = [],
        now: Date = Date()
    ) throws {
        guard state != .prepared, outcome.utf8.count <= 2_000, affectedIDs.count <= 100,
            affectedIDs.allSatisfy({ $0.utf8.count <= 512 })
        else { throw Failure.invalid }
        try withAccountLock(accountID) {
            var ledger = try load(accountID)
            guard let index = ledger.receipts.firstIndex(where: { $0.id == id }) else {
                throw Failure.missing
            }
            let old = ledger.receipts[index].state
            guard
                old == .prepared
                    || (old == .queued && (state == .delivered || state == .completed || state == .uncertain))
            else { throw Failure.invalid }
            ledger.receipts[index].state = state
            ledger.receipts[index].outcome = outcome
            ledger.receipts[index].updatedAt = now
            if !affectedIDs.isEmpty { ledger.receipts[index].affectedIDs = affectedIDs }
            if state == .uncertain,
                let run = ledger.runs.firstIndex(where: { $0.id == ledger.receipts[index].runID })
            {
                ledger.runs[run].reviewed = false
            }
            try save(ledger)
        }
    }
    func finishQueued(
        accountID: UUID, affectedID: String, state: State, outcome: String, now: Date = Date()
    ) throws {
        guard [.completed, .delivered, .uncertain].contains(state), outcome.utf8.count <= 2_000 else {
            throw Failure.invalid
        }
        try withAccountLock(accountID) {
            var ledger = try load(accountID)
            let matches = ledger.receipts.indices.filter {
                ledger.receipts[$0].state == .queued && ledger.receipts[$0].affectedIDs.contains(affectedID)
            }
            guard !matches.isEmpty else { return }
            for index in matches {
                ledger.receipts[index].state = state
                ledger.receipts[index].outcome = outcome
                ledger.receipts[index].updatedAt = now
                if state == .uncertain,
                    let run = ledger.runs.firstIndex(where: { $0.id == ledger.receipts[index].runID })
                {
                    ledger.runs[run].reviewed = false
                }
            }
            try save(ledger)
        }
    }
    func prune(accountID: UUID, olderThan cutoff: Date) throws {
        try withAccountLock(accountID) {
            var ledger = try load(accountID)
            // Never silently discard an unresolved or queued effect.
            let unresolvedRuns = Set(
                ledger.runs.filter { !$0.reviewed && ($0.endedAt == nil || $0.interrupted) }.map(\.id))
            ledger.receipts.removeAll {
                $0.updatedAt < cutoff && ![.prepared, .queued, .uncertain].contains($0.state)
                    && !unresolvedRuns.contains($0.runID)
            }
            let retainedRuns = Set(ledger.receipts.map(\.runID))
            ledger.runs.removeAll {
                $0.endedAt.map { $0 < cutoff } == true && !retainedRuns.contains($0.id)
            }
            try save(ledger)
        }
    }
    func delete(accountID: UUID) throws {
        try withAccountLock(accountID) {
            let url = fileURL(accountID: accountID)
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            try FileManager.default.removeItem(at: url)
            try PrivateFileStore.syncDirectory(directory)
        }
    }
}
