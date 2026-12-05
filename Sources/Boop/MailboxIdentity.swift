import Foundation

struct MailboxUIDIdentity: Codable, Equatable, Sendable {
    let mailbox: String
    let validity: UInt64
    let uid: UInt32
}

struct ArchiveUndoRecord: Sendable {
    let message: MailMessage
    let destination: MailboxUIDIdentity
}
