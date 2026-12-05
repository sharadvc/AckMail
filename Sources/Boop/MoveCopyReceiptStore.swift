import CryptoKit
import Darwin
import Foundation

/// Durable evidence for a COPY that has already started. This never queues an
/// offline action or replays work automatically. Only an explicit retry reads it.
enum MoveCopyReceiptStore {
    static var testingDirectory: URL?
    private static let failureLock = NSLock()
    private static var _lastFailure: StorageFailure?
    static var lastFailure: StorageFailure? {
        failureLock.lock(); defer { failureLock.unlock() }
        return _lastFailure
    }
    private static func failure(_ error: Error) -> StorageFailure {
        let value = (error as? StorageFailure) ?? StorageFailure(.moveReceipt, error: error)
        failureLock.lock(); _lastFailure = value; failureLock.unlock()
        StorageDiagnostics.record(value)
        return value
    }

    struct Receipt: Codable, Equatable {
        let uid: UInt32
        let validity: UInt64
        let messageID: String
        let flags: Set<String>
        let destination: String
        let destinationValidity: UInt64
        let minimumDestinationUID: UInt32?
        var identity: MailboxUIDIdentity?
        var key: String { "\(validity):\(uid)" }
    }
    private struct Ledger: Codable {
        var version = 1
        let accountID: UUID
        let mailbox: String
        var receipts: [String: Receipt] = [:]
    }

    /// A nonblocking advisory lease prevents another app/MCP process from
    /// issuing a concurrent fallback COPY in this folder. No thread mutex is
    /// held over network work; competing requests refuse instead of waiting.
    final class Lease {
        let accountID: UUID
        let mailbox: String
        let ledgerURL: URL
        private let descriptor: Int32
        fileprivate init(accountID: UUID, mailbox: String, ledgerURL: URL, descriptor: Int32) {
            self.accountID = accountID; self.mailbox = mailbox
            self.ledgerURL = ledgerURL; self.descriptor = descriptor
        }
        deinit {
            if flock(descriptor, LOCK_UN) != 0 { _ = failure(NSError(domain: NSPOSIXErrorDomain, code: Int(errno))) }
            if Darwin.close(descriptor) != 0 { _ = failure(NSError(domain: NSPOSIXErrorDomain, code: Int(errno))) }
        }
    }

    static func acquire(accountID: UUID, mailbox: String) throws -> Lease {
        let directory = testingDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop/MoveReceipts", isDirectory: true)
        do { try PrivateFileStore.secureDirectory(directory) }
        catch { throw failure(error) }
        let mailbox = mailbox.lowercased() == "inbox" ? "INBOX" : mailbox
        let digest = SHA256.hash(data: Data(mailbox.utf8)).map { String(format: "%02x", $0) }.joined()
        let url = directory.appendingPathComponent(accountID.uuidString + "-" + digest + ".json")
        let descriptor = Darwin.open(url.path + ".lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw failure(NSError(domain: NSPOSIXErrorDomain, code: Int(errno))) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            Darwin.close(descriptor)
            if code == EWOULDBLOCK {
                throw MailError("Another move is in progress in this mailbox. Retry after it finishes.")
            }
            throw failure(NSError(domain: NSPOSIXErrorDomain, code: Int(code)))
        }
        return Lease(accountID: accountID, mailbox: mailbox, ledgerURL: url, descriptor: descriptor)
    }

    private static func load(_ lease: Lease) throws -> Ledger {
        do {
            guard FileManager.default.fileExists(atPath: lease.ledgerURL.path) else {
                return Ledger(accountID: lease.accountID, mailbox: lease.mailbox)
            }
            let size = try lease.ledgerURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
            guard size <= 16 * 1024 * 1024 else { throw MailError("Move recovery information is too large. Complete pending moves in your provider first.") }
            let ledger = try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: lease.ledgerURL))
            guard ledger.version == 1, ledger.accountID == lease.accountID,
                  ledger.mailbox.utf8.elementsEqual(lease.mailbox.utf8),
                  ledger.receipts.allSatisfy({ key, value in
                      key == value.key && value.uid > 0 && value.validity > 0 && value.destinationValidity > 0
                      && value.messageID.utf8.count <= 4096 && !value.destination.isEmpty
                      && (value.identity.map { $0.mailbox.utf8.elementsEqual(value.destination.utf8) && $0.validity == value.destinationValidity && $0.uid > 0 } ?? true)
                  }) else { throw MailError("Move recovery information is invalid. It was preserved; check both folders before retrying.") }
            return ledger
        } catch { throw failure(error) }
    }

    static func read(_ lease: Lease, validity: UInt64, uids: [UInt32]) throws -> [UInt32: Receipt] {
        let ledger = try load(lease)
        return Dictionary(uniqueKeysWithValues: uids.compactMap { uid in
            ledger.receipts["\(validity):\(uid)"].map { (uid, $0) }
        })
    }

    static func save(_ records: [UInt32: Receipt], lease: Lease, confirmed: Bool = false) throws {
        do {
            var ledger = try load(lease)
            for receipt in records.values { ledger.receipts[receipt.key] = receipt }
            let data = try JSONEncoder().encode(ledger)
            guard data.count <= 16 * 1024 * 1024 else { throw MailError("Move recovery information is full. Check existing pending moves first.") }
            try PrivateFileStore.writeAtomically(data, to: lease.ledgerURL)
            if confirmed, let point = getenv("BOOP_FAULT"), String(cString: point) == "after-copy-receipt" {
                kill(getpid(), SIGKILL)
            }
        } catch { throw failure(error) }
    }

    /// Cleanup failure cannot turn a confirmed remote move into a failed action.
    /// The retained confirmed receipt is safe to reconcile on a later retry.
    static func complete(_ lease: Lease, validity: UInt64, uids: [UInt32]) {
        do {
            var ledger = try load(lease)
            for uid in uids { ledger.receipts["\(validity):\(uid)"] = nil }
            if ledger.receipts.isEmpty {
                if FileManager.default.fileExists(atPath: lease.ledgerURL.path) { try FileManager.default.removeItem(at: lease.ledgerURL) }
                try PrivateFileStore.syncDirectory(lease.ledgerURL.deletingLastPathComponent())
            } else { try PrivateFileStore.writeAtomically(JSONEncoder().encode(ledger), to: lease.ledgerURL) }
        } catch { _ = failure(error) }
    }
}
