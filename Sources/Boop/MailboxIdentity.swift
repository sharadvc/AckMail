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
    private var accountEpochs: [UUID: UInt64] = [:]

    struct Snapshot: Sendable {
        fileprivate let folders: [Key: UInt64]
        fileprivate let accounts: [UUID: UInt64]
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(folders: epochs, accounts: accountEpochs)
    }

    func ticket(accountID: UUID, mailbox: String, snapshot: Snapshot? = nil) -> MailboxActionTicket {
        let key = Key(accountID: accountID, mailbox: mailbox)
        let state = snapshot ?? self.snapshot()
        return MailboxActionTicket(store: self, key: key, epoch: state.folders[key] ?? 0,
                                  accountEpoch: state.accounts[accountID] ?? 0)
    }

    func invalidate(accountID: UUID, mailbox: String) {
        lock.lock()
        let key = Key(accountID: accountID, mailbox: mailbox)
        epochs[key, default: 0] &+= 1
        lock.unlock()
    }

    func invalidateAccount(_ accountID: UUID) {
        lock.lock()
        accountEpochs[accountID, default: 0] &+= 1
        lock.unlock()
    }

    fileprivate func isCurrent(key: Key, epoch: UInt64, accountEpoch: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return (epochs[key] ?? 0) == epoch && (accountEpochs[key.accountID] ?? 0) == accountEpoch
    }
}

struct MailboxActionTicket: Sendable {
    fileprivate let store: MailboxActionEpochs
    fileprivate let key: MailboxActionEpochs.Key
    fileprivate let epoch: UInt64
    fileprivate let accountEpoch: UInt64

    var isCurrent: Bool { store.isCurrent(key: key, epoch: epoch, accountEpoch: accountEpoch) }

    func validate(accountID: UUID, mailbox: String) throws {
        guard key.accountID == accountID, key.mailbox.utf8.elementsEqual(mailbox.utf8) else {
            throw MailError("This action does not belong to the selected account and mailbox. Select the message again.")
        }
        try validate()
    }

    func validate() throws {
        guard isCurrent else {
            throw MailError("This action expired when its mailbox was reset. Select the message again.")
        }
    }
}
