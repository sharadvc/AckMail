import Foundation

extension SelfTest {
    /// Dedicated loopback fixture only. This path never loads saved app accounts.
    @MainActor static func dovecotTest(configPath: String) async throws {
        struct Config: Decodable {
            let port: Int
            let mode: String
            let source: String
            let destination: String
            let validity: UInt64
            let uids: [UInt32]
            let messageIDs: [String]
            let refuseMoves: Bool?
        }
        let url = URL(fileURLWithPath: configPath).resolvingSymlinksInPath()
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
        guard url.path.hasPrefix(temporary), url.lastPathComponent == "dovecot-fixture.json" else {
            throw MailError("Use an isolated temporary Dovecot fixture configuration.")
        }
        let config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
        MoveCopyReceiptStore.testingDirectory = url.deletingLastPathComponent().appendingPathComponent("copy-receipts")
        guard (1024...65535).contains(config.port), config.validity > 0,
              config.source.hasPrefix("AckMailPhase0b-"), config.destination.hasPrefix("AckMailPhase0b-"),
              config.uids.count == config.messageIDs.count, !config.uids.isEmpty else {
            throw MailError("Invalid dedicated Dovecot fixture.")
        }
        var account = Account(preset: .custom, email: "ackmail-phase0b@example.test", username: "ackmail-phase0b@example.test")
        account.imapHost = "127.0.0.1"
        account.imapPort = config.port
        account.imapSecurity = .none
        let password = "ackmail-local-fixture-only"
        let fixtureEpochs = MailboxActionEpochs()
        func fixtureTicket(_ mailbox: String) -> MailboxActionTicket {
            fixtureEpochs.ticket(accountID: account.id, mailbox: mailbox)
        }
        let ids = Dictionary(zip(config.uids, config.messageIDs), uniquingKeysWith: { first, _ in first })
        var output: [String: Any] = ["mode": config.mode, "guard_triggered": false]
        if config.refuseMoves == true && ["single", "bulk", "undo"].contains(config.mode) {
            if config.mode == "bulk" {
                let result = try IMAPSession.moveMany(account, password, uids: config.uids, from: config.source,
                    to: config.destination, expectedValidity: config.validity, messageIDs: ids, actionTicket: fixtureTicket(config.source))
                guard result.moved.isEmpty, Set(result.failed) == Set(config.uids) else { throw MailError("Unsafe bulk move was not refused.") }
            } else {
                do {
                    _ = try IMAPSession.move(account, password, uid: config.uids[0], from: config.source,
                        to: config.destination, expectedValidity: config.validity, messageID: config.messageIDs[0], actionTicket: fixtureTicket(config.source))
                    throw MailError("Unsafe move was not refused.")
                } catch {
                    guard error.localizedDescription.contains("does not support a safe move") else { throw error }
                }
            }
            output["guard_triggered"] = true
        } else { switch config.mode {
        case "single", "undo", "undo-zero", "undo-multiple":
            let identity = try IMAPSession.move(account, password, uid: config.uids[0], from: config.source,
                to: config.destination, expectedValidity: config.validity, messageID: config.messageIDs[0], actionTicket: fixtureTicket(config.source))
            if config.mode.hasPrefix("undo-"), identity == nil {
                output["guard_triggered"] = true
                break
            }
            guard !config.mode.hasPrefix("undo-") else { throw MailError("An ambiguous undo identity was accepted.") }
            guard let identity else { throw MailError("Move did not produce a verifiable destination identity.") }
            output["destination_validity"] = identity.validity
            output["destination_uid"] = identity.uid
            if config.mode == "undo" {
                let message = MailMessage(accountID: account.id, uid: config.uids[0], mailbox: config.source, role: .other,
                    fromName: "Fixture", fromAddr: "fixture@example.test", subject: "", date: nil, isRead: false,
                    messageID: config.messageIDs[0], preview: "")
                try IMAPSession.undoMove(ArchiveUndoRecord(message: message, destination: identity, actionTicket: fixtureTicket(identity.mailbox)), account: account, password: password)
            }
        case "bulk":
            let result = try IMAPSession.moveMany(account, password, uids: config.uids, from: config.source,
                to: config.destination, expectedValidity: config.validity, messageIDs: ids, actionTicket: fixtureTicket(config.source))
            guard result.failed.isEmpty, Set(result.moved) == Set(config.uids),
                  result.identities.count == config.uids.count else { throw MailError("Incomplete bulk move or undo identities.") }
            output["moved"] = result.moved.count
        case "read":
            try IMAPSession.setRead(account, password, uid: config.uids[0], mailbox: config.source,
                read: true, expectedValidity: config.validity, actionTicket: fixtureTicket(config.source))
        case "guard", "epoch":
            AppModel.testingStoreDirectory = url.deletingLastPathComponent()
            LocalSearchIndex.testingDatabaseURL = url.deletingLastPathComponent().appendingPathComponent("fixture.sqlite")
            OfflineBodyStore.testingRootDirectory = url.deletingLastPathComponent().appendingPathComponent("offline")
            let model = AppModel.phase0bFixture(accounts: [account], messageCount: 3,
                                              mailbox: config.source, validity: config.validity)
            let ticket = model.mailboxActionTicket(accountID: account.id, mailbox: config.source)
            let actionTicket = ticket
            let operations: [() throws -> Void] = [
                { try IMAPSession.setRead(account, password, uid: config.uids[0], mailbox: config.source,
                    read: true, expectedValidity: config.validity, actionTicket: actionTicket) },
                { _ = try IMAPSession.move(account, password, uid: config.uids[0], from: config.source,
                    to: config.destination, expectedValidity: config.validity, actionTicket: actionTicket) },
                { _ = try IMAPSession.moveMany(account, password, uids: config.uids, from: config.source,
                    to: config.destination, expectedValidity: config.validity, actionTicket: actionTicket) },
            ]
            let queue = DispatchQueue(label: "ackmail.dovecot.queued-actions")
            let group = DispatchGroup()
            queue.suspend()
            for operation in operations {
                group.enter()
                queue.async {
                    defer { group.leave() }
                    do {
                        try operation()
                        print("Dovecot fixture mutated an invalidated identity")
                        exit(1)
                    } catch {
                        let expected = config.mode == "epoch" ? "action expired" : "mailbox identity could not be confirmed"
                        guard error.localizedDescription.contains(expected) else {
                            print("Dovecot guard fixture returned an unexpected error")
                            exit(1)
                        }
                    }
                }
            }
            if config.mode == "epoch" {
                try await model.phase0bResetFixtureMailbox(accountID: account.id, mailbox: config.source)
            }
            queue.resume()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                group.notify(queue: .global()) { continuation.resume() }
            }
            output["guard_triggered"] = true
        default: throw MailError("Unknown Dovecot fixture mode.")
        } }
        output["status"] = "PASS"
        print(String(decoding: try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]), as: UTF8.self))
    }
}
