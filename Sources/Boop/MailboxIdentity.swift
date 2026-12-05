import Foundation

struct MailboxUIDIdentity: Codable, Equatable, Sendable {
    let mailbox: String
    let validity: UInt64
    let uid: UInt32
}

struct ArchiveUndoRecord: Sendable {
    let message: MailMessage
    let destination: MailboxUIDIdentity
    var actionTicket: MailboxActionTicket? = nil
}

/// An in-process generation for pending work, independent of server UIDVALIDITY.
final class MailboxActionEpochs: @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let accountID: UUID
        let mailbox: String
    }
    private let lock = NSLock()
    private var epochs: [Key: UInt64] = [:]

    func snapshot() -> [Key: UInt64] {
        lock.lock()
        defer { lock.unlock() }
        return epochs
    }

    func ticket(accountID: UUID, mailbox: String, snapshot: [Key: UInt64]? = nil) -> MailboxActionTicket {
        let key = Key(accountID: accountID, mailbox: mailbox)
        let epoch = (snapshot ?? self.snapshot())[key] ?? 0
        return MailboxActionTicket(store: self, key: key, epoch: epoch)
    }

    func invalidate(accountID: UUID, mailbox: String) {
        lock.lock()
        let key = Key(accountID: accountID, mailbox: mailbox)
        epochs[key, default: 0] &+= 1
        lock.unlock()
    }

    fileprivate func isCurrent(key: Key, epoch: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return (epochs[key] ?? 0) == epoch
    }
}

struct MailboxActionTicket: Sendable {
    fileprivate let store: MailboxActionEpochs
    fileprivate let key: MailboxActionEpochs.Key
    fileprivate let epoch: UInt64

    var isCurrent: Bool { store.isCurrent(key: key, epoch: epoch) }

    func validate() throws {
        guard isCurrent else {
            throw MailError("This action expired when its mailbox was reset. Select the message again.")
        }
    }
}
