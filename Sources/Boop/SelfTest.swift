import Foundation

/// `Boop --selftest [port]` — runs the IMAP/SMTP/MIME stack against a plain local mock server.
enum SelfTest {
    @MainActor
    static func historyTest() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-chat-test-\(UUID().uuidString)")
        defer { AppModel.testingStoreDirectory = nil; try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            AppModel.testingStoreDirectory = dir
            let model = AppModel()
            let chat = ChatModel(model: model)
            chat.lines.append(.init(role: .user, text: "First question"))
            chat.lines.append(.init(role: .assistant, text: "First answer", sources: ["source-id"]))
            let firstID = chat.activeConversationID
            chat.newChat()
            chat.lines.append(.init(role: .user, text: "Second question"))
            chat.flushHistory()
            let restored = ChatModel(model: model)
            guard restored.history.count == 2, restored.lines.first?.text == "Second question" else {
                print("Chat history did not survive restart"); exit(1)
            }
            restored.openConversation(firstID)
            guard restored.lines.count == 2, restored.lines.last?.sources == ["source-id"] else {
                print("Chat history could not restore its transcript and sources"); exit(1)
            }
            restored.flushHistory()
            let url = dir.appendingPathComponent("assistant-history.json")
            try Data("invalid history".utf8).write(to: url, options: .atomic)
            let damaged = ChatModel(model: model)
            damaged.lines.append(.init(role: .user, text: "Do not overwrite"))
            damaged.flushHistory()
            guard damaged.historyError != nil, try Data(contentsOf: url) == Data("invalid history".utf8) else {
                print("Invalid chat history was not preserved"); exit(1)
            }
            print("Chat history persistence, conversation switching and recovery OK")
        } catch { print("Chat history test failed: \(error.localizedDescription)"); exit(1) }
    }

    @MainActor
    static func summaryTest() async {
        let text = String(repeating: "Hello 世界 🌍. ", count: 500) + "Final deadline: Friday."
        let chunks = SummaryBudget.chunks(text, maxBytes: 4000)
        guard chunks.joined() == text, chunks.allSatisfy({ $0.utf8.count <= 4000 }),
              SummaryBudget.prefix("a🌍b", maxBytes: 4) == "a",
              SummaryBudget.isContextFailure("Exceeded model context window size"),
              SummaryBudget.isContextFailure("context size exceeded") else {
            print("Summary chunking failed"); exit(1)
        }
        var processed = ""
        var retries = 0
        do {
            let summary = try await SummaryBudget.summarize(text) { part, prior in
                guard prior.utf8.count <= SummaryBudget.priorBytes else { throw MailError("Summary exceeded budget") }
                if part.utf8.count > 800 { retries += 1; throw SummaryBudget.Failure.contextLimit }
                processed += part
                return "Updated summary"
            }
            guard processed == text, retries > 0, summary == "Updated summary" else {
                print("Summary retry omitted content"); exit(1)
            }
            do {
                _ = try await SummaryBudget.summarize("tiny") { _, _ in throw SummaryBudget.Failure.contextLimit }
                print("Summary should have reported an unrecoverable error"); exit(1)
            } catch {
                guard !SummaryBudget.isContextFailure(error.localizedDescription) else { print("Raw context error leaked"); exit(1) }
            }
            print("Summary Unicode chunking, context retries and failure handling OK")
        } catch { print("Summary test failed: \(error.localizedDescription)"); exit(1) }
    }

    @MainActor
    static func modelTest() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-model-test-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir); AppModel.testingStoreDirectory = nil }
            AppModel.testingStoreDirectory = dir
            var account = Account(preset: .custom, email: "fixture@example.com", username: "fixture")
            account.imapHost = "127.0.0.1"
            let message = MailMessage(accountID: account.id, uid: 1, mailbox: "INBOX", role: .inbox,
                                      fromName: "Fixture", fromAddr: "fixture@example.com", subject: "Hello",
                                      date: nil, isRead: false, messageID: "<fixture>", preview: "")
            let old: [UUID: [FolderRole: [UInt32: MailMessage]]] = [account.id: [.inbox: [1: message]]]
            try JSONEncoder().encode([account]).write(to: dir.appendingPathComponent("accounts.json"))
            try JSONEncoder().encode(old).write(to: dir.appendingPathComponent("cache.json"))
            try JSONEncoder().encode([account.id: UInt32(0)]).write(to: dir.appendingPathComponent("inbox-watermarks.json"))
            let model = AppModel()
            for _ in 0..<100 where model.loadedCount != 1 {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            guard model.loadedCount == 1, model.detail == .empty else { print("Cache migration failed"); exit(1) }
            guard model.newestUID(account.id, .inbox) == 0 else {
                print("Inbox notification watermark was incorrectly taken from the backfill cache"); exit(1)
            }
            var alreadyRead = message
            alreadyRead.isRead = true
            guard AppModel.notificationCandidates([alreadyRead], after: 0).count == 1,
                  AppModel.notificationCandidates([alreadyRead], after: nil).isEmpty,
                  AppModel.notificationCandidates([alreadyRead], after: 1).isEmpty else {
                print("New-mail notification selection failed"); exit(1)
            }
            model.show(.inbox)
            guard model.detail == .empty, model.visible.count == 1 else { print("Inbox navigation failed"); exit(1) }
            model.snooze(message, until: Date().addingTimeInterval(3600))
            guard model.visible.isEmpty, model.snoozed.count == 1 else { print("Snooze failed"); exit(1) }
            model.wake(message.id)
            guard model.visible.count == 1, model.snoozed.isEmpty else { print("Wake failed"); exit(1) }
            model.folders[account.id] = [Folder(name: "INBOX", role: .inbox), Folder(name: "Archive", role: .archive)]
            model.move(message, to: .archive)
            guard model.pendingMoveIDs.contains(message.id), !model.visible.contains(where: { $0.id == message.id }) else {
                print("Pending move was not hidden immediately"); exit(1)
            }
            for _ in 0..<300 where model.pendingMoveIDs.contains(message.id) {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            guard !model.pendingMoveIDs.contains(message.id), model.visible.contains(where: { $0.id == message.id }), model.actionError != nil else {
                print("Failed move was not restored"); exit(1)
            }
            var sent = message
            sent.role = .sent; sent.mailbox = "Sent"; sent.date = Date(); sent.messageID = "<sent@example>"
            model.setFollowUpReminder(sent, after: 86_400)
            guard model.followUpReminders.count == 1, model.followUpReminders[0].state == .waiting,
                  FileManager.default.fileExists(atPath: dir.appendingPathComponent("follow-up-reminders.json").path) else {
                print("Follow-up reminder persistence failed"); exit(1)
            }
            model.removeFollowUpReminder(sent.id)
            guard model.followUpReminders.isEmpty else { print("Follow-up reminder removal failed"); exit(1) }
            var draft = Draft(); draft.accountID = account.id; draft.to = "recipient@example.com"; draft.body = "fixture"; draft.html = "<b>fixture</b>"; draft.bcc = "hidden@example.com"; draft.attachments = [OutgoingAttachment(name: "test.txt", data: Data("test".utf8))]
            guard model.enqueue(draft, at: Date().addingTimeInterval(3600)) == nil, let queued = model.scheduled.first else {
                print("Queue failed"); exit(1)
            }
            model.restoreScheduled(queued)
            guard model.scheduled.isEmpty, model.draft.to == draft.to, model.draft.body == draft.body, model.draft.html == draft.html, model.draft.bcc == draft.bcc, model.draft.attachments == draft.attachments, model.detail == .compose else {
                print("Draft restoration failed"); exit(1)
            }
            model.showActionNotice("First")
            try await Task.sleep(nanoseconds: 1_000_000_000)
            model.showActionNotice("Second")
            try await Task.sleep(nanoseconds: 1_700_000_000)
            guard model.actionNotice == "Second" else { print("Older notice dismissed a newer one"); exit(1) }
            try await Task.sleep(nanoseconds: 1_000_000_000)
            guard model.actionNotice == nil else { print("Notice did not dismiss"); exit(1) }
            print("Cache migration, inbox navigation, snooze, reminders, queue restoration and notice timing OK")
        } catch { print("Model test failed: \(error.localizedDescription)"); exit(1) }
    }

    static func featureTest() {
        do {
            let serverWindow: [UInt32: Bool] = [10: false, 12: true]
            guard AppModel.shouldRemoveDuringSync(11, lower: 10, upper: 12, serverUIDs: serverWindow),
                  !AppModel.shouldRemoveDuringSync(13, lower: 10, upper: 12, serverUIDs: serverWindow),
                  !AppModel.shouldRemoveDuringSync(9, lower: 10, upper: 12, serverUIDs: serverWindow),
                  !AppModel.shouldRemoveDuringSync(12, lower: 10, upper: 12, serverUIDs: serverWindow) else {
                fatalError("Sync snapshot reconciliation failed")
            }
            var fixtureAccount = Account(preset: .gmail, email: "fixture@example.com", username: "fixture@example.com")
            var classification = MailMessage(accountID: fixtureAccount.id, uid: 1, mailbox: "INBOX", role: .inbox,
                                             fromName: "Service", fromAddr: "noreply@example.com", subject: "Your verification code",
                                             date: nil, isRead: false, messageID: "<test@example.com>", preview: "", listUnsubscribe: "<https://example.com/unsubscribe>")
            guard classification.smartCategory == .updates else { throw MailError("Verification message classified as promotion") }
            let originalKey = MailOrganization.key(for: classification)
            classification.mailbox = "Archive"
            classification.uid = 2
            guard MailOrganization.key(for: classification) == originalKey else { throw MailError("Labels do not follow a message across folders") }
            var organization = MailOrganization()
            organization.labels = ["Work"]
            organization.messageLabels[originalKey] = ["Work"]
            organization.categories[originalKey] = .primary
            let restoredOrganization = try JSONDecoder().decode(MailOrganization.self, from: JSONEncoder().encode(organization))
            guard restoredOrganization.messageLabels[originalKey] == ["Work"], restoredOrganization.categories[originalKey] == .primary else { throw MailError("Mail organization did not persist") }
            fixtureAccount.addedAt = Date(timeIntervalSince1970: 1000)
            fixtureAccount.lastSyncedAt = Date(timeIntervalSince1970: 2000)
            let encodedAccount = try JSONEncoder().encode(fixtureAccount)
            let restoredAccount = try JSONDecoder().decode(Account.self, from: encodedAccount)
            guard restoredAccount.addedAt == fixtureAccount.addedAt, restoredAccount.lastSyncedAt == fixtureAccount.lastSyncedAt,
                  var legacy = try JSONSerialization.jsonObject(with: encodedAccount) as? [String: Any] else {
                print("Account timestamps failed to persist"); exit(1)
            }
            legacy.removeValue(forKey: "addedAt"); legacy.removeValue(forKey: "lastSyncedAt")
            let oldAccount = try JSONDecoder().decode(Account.self, from: JSONSerialization.data(withJSONObject: legacy))
            guard oldAccount.addedAt == nil, oldAccount.lastSyncedAt == nil else {
                print("Legacy account migration failed"); exit(1)
            }
            guard Preset.gmail.normalizedPassword("abcd efgh\nijkl mnop") == "abcdefghijklmnop",
                  Preset.custom.normalizedPassword("a b") == "a b" else {
                print("Account password normalization failed"); exit(1)
            }
            let historyDir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-history-test-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: historyDir) }
            let historyURL = historyDir.appendingPathComponent("history.json")
            try ChatHistoryFileStore.write(Data("first".utf8), to: historyURL)
            try ChatHistoryFileStore.write(Data("second".utf8), to: historyURL)
            let savedHistory = try Data(contentsOf: historyURL)
            let permissions = (try FileManager.default.attributesOfItem(atPath: historyURL.path)[.posixPermissions] as? NSNumber)?.intValue
            guard savedHistory == Data("second".utf8), permissions == 0o600 else {
                print("Private history storage failed"); exit(1)
            }
            let cachedMessage = Data("Message-ID: <cached@example>\r\nSubject: Hi\r\n\r\nHello".utf8)
            let cacheAccount = UUID()
            guard OfflineBodyStore.cacheKey(for: "abc", accountID: cacheAccount).hasSuffix(".eml"),
                  OfflineBodyStore.cacheKey(for: "abc", accountID: cacheAccount) != OfflineBodyStore.cacheKey(for: "abc", accountID: UUID()),
                  OfflineBodyStore.matches(cachedMessage, expectedMessageID: "<cached@example>"),
                  !OfflineBodyStore.matches(cachedMessage, expectedMessageID: "<other@example>") else {
                print("Offline message identity check failed"); exit(1)
            }
            let calendarID = UUID()
            func calendarMessage(_ uid: UInt32, _ date: Date) -> MailMessage {
                MailMessage(accountID: calendarID, uid: uid, mailbox: "INBOX", role: .inbox,
                            fromName: "Organizer", fromAddr: "organizer@example.com", subject: "Invite",
                            date: date, isRead: false, messageID: "<\(uid)@example.com>", preview: "")
            }
            func invitation(_ m: MailMessage, _ component: String, method: String = "REQUEST") -> Data {
                Data("Message-ID: \(m.messageID)\r\nContent-Type: text/calendar; charset=utf-8\r\n\r\nBEGIN:VCALENDAR\r\nMETHOD:\(method)\r\nBEGIN:VEVENT\r\n\(component)\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n".utf8)
            }
            let oldInvite = calendarMessage(1, Date(timeIntervalSince1970: 100))
            let update = calendarMessage(2, Date(timeIntervalSince1970: 200))
            let oldData = invitation(oldInvite, "UID:event-1\r\nSEQUENCE:0\r\nDTSTART:20261110T120000Z\r\nSUMMARY:Old time")
            let newData = invitation(update, "UID:event-1\r\nSEQUENCE:1\r\nDTSTART;TZID=America/New_York:20261110T100000\r\nSUMMARY:Planning\\, revised")
            let bodies = [oldInvite.id: oldData, update.id: newData]
            let calendarEvents = MailCalendarIndex.events(in: [oldInvite, update], suppliedBodies: bodies)
            guard calendarEvents.count == 1, calendarEvents[0].title == "Planning, revised",
                  calendarEvents[0].start == ISO8601DateFormatter().date(from: "2026-11-10T15:00:00Z") else {
                print("Calendar update or timezone handling failed"); exit(1)
            }
            let cancellation = calendarMessage(3, Date(timeIntervalSince1970: 300))
            let cancelled = invitation(cancellation, "UID:event-1\r\nSEQUENCE:2", method: "CANCEL")
            guard MailCalendarIndex.events(in: [oldInvite, update, cancellation], suppliedBodies: bodies.merging([cancellation.id: cancelled]) { _, new in new }).isEmpty else {
                print("Calendar cancellation handling failed"); exit(1)
            }
            guard VerificationCode.extract(from: "Your verification code is 482913") == "482913",
                  VerificationCode.extract(from: "739104 is your one-time code") == "739104",
                  VerificationCode.extract(from: "Invoice 482913") == nil,
                  VerificationCode.extract(from: "Security update for 2026") == nil else {
                print("Verification code detection failed"); exit(1)
            }
            let query = try SearchQuery.criteria(#"from:"Jane Doe" subject:invoice after:2026-11-01"#)
            guard SearchQuery.localTerms("hello world") == ["hello", "world"], SearchQuery.localTerms("from:someone") == nil,
                  SearchQuery.localTerms("\"hello world\"") == nil else { print("Local search classification failed"); exit(1) }
            guard query.contains(#"FROM "Jane Doe""#), query.contains(#"SUBJECT "invoice""#),
                  query.contains("SINCE 1-Nov-2026") else { print("Search filter parsing failed: \(query)"); exit(1) }
            do { _ = try SearchQuery.criteria("bad\nquery"); print("Unsafe search was accepted"); exit(1) } catch { }
            do { _ = try SearchQuery.criteria("after:2026-99-99"); print("Invalid date was accepted"); exit(1) } catch { }
            guard try SearchQuery.criteria("has:attachment") == "ALL", SearchQuery.requiresAttachment("has:attachment") else {
                print("Attachment filter parsing failed"); exit(1)
            }
            let attachmentCriteria = try SearchQuery.criteria("HDFC statement has:attachment")
            guard SearchQuery.serverCriteria(attachmentCriteria, gmailAttachmentPreview: true).contains(#"X-GM-RAW "has:attachment""#),
                  SearchQuery.serverCriteria(attachmentCriteria, gmailAttachmentPreview: false) == attachmentCriteria else {
                print("Gmail attachment preview filter failed"); exit(1)
            }
            let raw = """
            Content-Type: multipart/mixed; boundary="sample"

            --sample
            Content-Type: text/plain

            Hello
            --sample
            Content-Type: text/plain; name="note.txt"
            Content-Disposition: attachment; filename="note.txt"
            Content-Transfer-Encoding: base64

            dGVzdA==
            --sample--

            """.replacingOccurrences(of: "\n", with: "\r\n")
            let parsed = MIME.parse(Data(raw.utf8))
            guard parsed.attachments.count == 1, parsed.attachments[0].name == "note.txt",
                  parsed.attachments[0].data == Data("test".utf8) else { print("Attachment decoding failed"); exit(1) }
            guard MailSignature.initial("  Thanks,\nTaylor  ") == "\n\nThanks,\nTaylor",
                  MailSignature.adding(to: "Hello\n", signature: "Thanks") == "Hello\n\nThanks",
                  MailSignature.adding(to: "Hello\n\nThanks", signature: "Thanks") == "Hello\n\nThanks",
                  MailSignature.preserving(from: "Draft\n\nThanks", replacement: "Rewritten", signature: "Thanks") == "Rewritten\n\nThanks",
                  MailSignature.preserving(from: "Draft", replacement: "Rewritten", signature: "Thanks") == "Rewritten" else {
                print("Signature handling failed"); exit(1)
            }
            let replyAll = MIME.replyAllRecipients(headers: ["reply-to": "Reply <reply@example.com>", "to": "me@example.com, other@example.com", "cc": "OTHER@example.com, cc@example.com"], fallbackFrom: "sender@example.com", fallbackTo: "", ownAddresses: ["ME@example.com"])
            guard replyAll.to == ["reply@example.com", "other@example.com"], replyAll.cc == ["cc@example.com"] else {
                print("Reply all recipient handling failed"); exit(1)
            }
            try AttachmentPolicy.validateSizes([10_000_000, 15_000_000])
            do {
                try AttachmentPolicy.validateSizes([10_000_000, 15_000_001])
                print("Oversized attachments accepted"); exit(1)
            } catch { }
            let gif = Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==")!
            guard AttachmentPolicy.isImage(gif), !AttachmentPolicy.isImage(Data("not an image".utf8)) else {
                print("Image attachment validation failed"); exit(1)
            }
            let gifMessage = MIME.build(from: "sender@example.com", to: ["to@example.com"], cc: [], subject: "GIF", body: "Hi", inReplyTo: nil, attachments: [OutgoingAttachment(name: "animation.gif", data: gif)])
            guard String(decoding: gifMessage, as: UTF8.self).contains("Content-Type: image/gif") else {
                print("GIF content type failed"); exit(1)
            }
            let attachment = OutgoingAttachment(name: "résumé.pdf", data: Data([0, 1, 2, 255]))
            let built = MIME.build(from: "sender@example.com", to: ["to@example.com"], cc: [], subject: "Test", body: "Hello", inReplyTo: nil, attachments: [attachment])
            let roundTrip = MIME.parse(built)
            guard roundTrip.text?.contains("Hello") == true, roundTrip.attachments.first?.name == attachment.name,
                  roundTrip.attachments.first?.data == attachment.data else { print("Outgoing attachment round trip failed"); exit(1) }
            let formatted = MIME.build(from: "sender@example.com", to: ["to@example.com"], cc: [], subject: "Rich", body: "Hello", inReplyTo: nil, attachments: [attachment], html: "<p><strong>Hello</strong></p>")
            let richParsed = MIME.parse(formatted)
            guard richParsed.text?.contains("Hello") == true, richParsed.html?.contains("<strong>Hello</strong>") == true,
                  richParsed.attachments.first?.data == attachment.data else { print("Rich reply MIME round trip failed"); exit(1) }
            let account = UUID()
            let root = MailMessage(accountID: account, uid: 1, mailbox: "INBOX", role: .inbox, fromName: "", fromAddr: "",
                                   subject: "Hello", date: nil, isRead: false, messageID: "<root@example>", preview: "")
            let reply = MailMessage(accountID: account, uid: 2, mailbox: "Sent", role: .sent, fromName: "", fromAddr: "",
                                    subject: "Re: Hello", date: nil, isRead: true, messageID: "<reply@example>", preview: "",
                                    references: "<root@example>", threadMetadataVersion: 1)
            guard root.threadKey == reply.threadKey else { print("Conversation grouping failed"); exit(1) }
            print("Search filters, attachment decoding, and conversation headers OK")
        } catch { print("Feature test failed: \(error.localizedDescription)"); exit(1) }
    }

    /// Verifies the installed Rust library and its Swift bridge without opening a window.
    static func coreTest() {
        guard RustCore.isAvailable else { print("Rust core not loaded"); exit(1) }
        guard RustCore.lineEnd(in: Array("abc\r\n".utf8), scanned: 4) == 3,
              RustCore.newUIDs([3, 9, 12], known: 9) == Set([12]),
              RustCore.decodeQuotedPrintable(Array("one=20two=\r\nend".utf8)) == Data("one twoend".utf8) else {
            print("Rust core bridge failed"); exit(1)
        }
        print("Rust core bridge OK")
    }

    static func idleTest() {
        var a = Account(preset: .custom, email: "test@example.com", username: "test")
        a.imapHost = "127.0.0.1"; a.imapPort = 11442; a.imapSecurity = .none
        do {
            guard try IMAPSession.waitForInboxChange(a, "test") == .changed else { print("IDLE change failed"); exit(1) }
            a.imapPort = 11443
            guard try IMAPSession.waitForInboxChange(a, "test") == .unsupported else { print("IDLE fallback failed"); exit(1) }
            print("IDLE updates and polling fallback OK")
        } catch { print("IDLE failed: \(error.localizedDescription)"); exit(1) }
    }

    /// Requires the local Tests/backfill_mock.py fixture on port 11441.
    static func backfillTest() {
        var a = Account(preset: .custom, email: "test@example.com", username: "test")
        a.imapHost = "127.0.0.1"; a.imapPort = 11441; a.imapSecurity = .none
        var known: Set<UInt32> = [234, 235]
        do {
            var total = 0
            for expected in [100, 100, 33, 0] {
                let result = try IMAPSession.backfill(a, "test", mailbox: "Custom", role: .other, known: known, expectedValidity: 7, includeFlags: true)
                guard result.uidValidity == 7, result.messages.count == expected, result.serverUIDs.count == 235,
                      result.unreadUIDs == Set([42, 99]),
                      result.messages.allSatisfy({ $0.mailbox == "Custom" && $0.role == .other && !known.contains($0.uid) }) else {
                    print("Backfill batch mismatch"); exit(1)
                }
                total += result.messages.count
                known.formUnion(result.messages.map(\.uid))
            }
            guard total == 233, known.count == 235 else { print("Backfill incomplete"); exit(1) }
            let reset = try IMAPSession.backfill(a, "test", mailbox: "Custom", role: .other, known: known, expectedValidity: 6)
            guard reset.uidValidity == 7, reset.messages.count == 100 else { print("UIDVALIDITY reset failed"); exit(1) }
            let criteria = try SearchQuery.criteria("from:sender after:2026-01-01")
            let found = try IMAPSession.search(a, "test", mailbox: "Custom", query: "", includeBodies: true, role: .other, criteria: criteria)
            guard Set(found.map(\.uid)) == Set([42, 99]), found.allSatisfy({ $0.role == .other }) else {
                print("Folder search failed"); exit(1)
            }
            let limited = try IMAPSession.searchHeaders(a, "test", mailbox: "Custom", role: .other,
                                                        criteria: "TEXT \"ALLQUERY\"", limit: 3)
            guard limited.total == 235, limited.messages.map(\.uid) == [235, 234, 233] else {
                print("Bounded search count or order failed"); exit(1)
            }
            let fallback = try IMAPSession.searchHeaders(a, "test", mailbox: "Custom", role: .other,
                                                          criteria: "TEXT \"FALLBACK\"")
            guard fallback.total == 2, Set(fallback.messages.map(\.uid)) == Set([42, 99]) else {
                print("Search retry without CHARSET failed"); exit(1)
            }
            let empty = try IMAPSession.searchHeaders(a, "test", mailbox: "Custom", role: .other,
                                                       criteria: "SINCE 11-Nov-2026")
            guard empty.total == 0, empty.messages.isEmpty else {
                print("A completed empty search was reported as a failure"); exit(1)
            }
            var cursor: UInt32?
            var searchIDs: Set<UInt32> = []
            repeat {
                let page = try IMAPSession.searchPage(a, "test", mailbox: "Custom", query: "ALLQUERY",
                                                      includeBodies: true, role: .other, beforeUID: cursor)
                searchIDs.formUnion(page.messages.map(\.uid))
                cursor = page.nextBefore
            } while cursor != nil
            guard searchIDs.count == 235 else { print("Search pagination failed"); exit(1) }
            let body = try IMAPSession.body(a, "test", uid: 42, mailbox: "Custom", markRead: false)
            guard body.text == "Hello" else { print("Read-only message fetch failed"); exit(1) }
            print("Backfill, UIDVALIDITY, paginated search, and read-only fetch OK")
        } catch { print("Backfill failed: \(error.localizedDescription)"); exit(1) }
    }

    /// `Boop --synctest` — runs incremental sync against /tmp/boop-test/sync_mock.py (port 11440).
    /// Writes the mock's mailbox state between runs to check new-only fetches, flag updates and deletions.
    static func syncTest() {
        let path = "/tmp/boop-test/sync_state.json"
        func write(_ rows: [(UInt32, Bool)]) {
            let arr: [[String: Any]] = rows.map { uid, read in
                let raw = "From: a\(uid)@x.com\r\nSubject: m\(uid)\r\nDate: Fri, 6 Nov 2026 10:00:00 +0000\r\nMessage-ID: <\(uid)@x>\r\n\r\nbody \(uid)\r\n"
                return ["uid": Int(uid), "read": read, "raw": Data(raw.utf8).base64EncodedString()]
            }
            try? JSONSerialization.data(withJSONObject: arr).write(to: URL(fileURLWithPath: path))
        }
        var a = Account(preset: .custom, email: "me@test.dev", username: "me")
        a.imapHost = "127.0.0.1"; a.imapPort = 11440; a.imapSecurity = .none
        func run(_ label: String, _ known: UInt32?) {
            do {
                let r = try IMAPSession.sync(a, "pw", mailbox: "INBOX", role: .inbox, known: known)
                let flags = r.read.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value ? "read" : "unread")" }.joined(separator: " ")
                print(label, "fetched:", r.fetched.map(\.uid).sorted(), "| window:", flags, "| unseen:", r.unseen)
            } catch { print(label, "FAILED:", error.localizedDescription) }
        }
        write([(11, false), (12, true), (13, false)])
        run("full      ", nil)
        run("nothing   ", 13)
        write([(11, true), (13, false), (14, false)])     // 11 marked read, 12 deleted, 14 arrived
        run("delta     ", 13)
    }

    static func run() {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--accountsearchtest"), args.count > index + 2 {
            let email = args[index + 1]
            let input = args[index + 2]
            let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop/accounts.json")
            guard let data = try? Data(contentsOf: url),
                  let accounts = try? JSONDecoder().decode([Account].self, from: data),
                  let account = accounts.first(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }),
                  let password = Keychain.get(account.id.uuidString) else {
                print("No saved account or Keychain credential matches that email.")
                return
            }
            do {
                let criteria = try SearchQuery.criteria(input)
                let result = try IMAPSession.searchHeaders(account, password, mailbox: "INBOX", role: .inbox,
                                                            criteria: criteria, limit: 10)
                print("IMAP search OK · \(result.total) matching inbox message(s); loaded \(result.messages.count) headers.")
            } catch {
                print("IMAP search failed: \(error.localizedDescription)")
                exit(1)
            }
            return
        }
        if let index = args.firstIndex(of: "--movetest"), args.count > index + 1, let port = Int(args[index + 1]) {
            var account = Account(preset: .custom, email: "test@example.test", username: "test")
            account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
            if args.contains("--movemissing") {
                do {
                    try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive")
                    fatalError("Missing message was reported as moved")
                } catch {
                    guard error.localizedDescription.contains("no longer") else { fatalError("Unexpected failure: \(error)") }
                    print("Missing message rejected")
                    return
                }
            }
            do {
                try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive")
                let result = try IMAPSession.moveMany(account, "test", uids: [2, 3], from: "INBOX", to: "Archive")
                if args.contains("--movefail") {
                    guard result.moved.isEmpty, result.failed == [2, 3] else { fatalError("Unexpected failure result") }
                } else {
                    guard result.moved == [2, 3], result.failed.isEmpty else { fatalError("Unexpected move result") }
                }
                print("IMAP move test passed")
            } catch { fatalError("IMAP move test failed: \(error)") }
            return
        }
        if args.contains("--dumpinbox") {
            // Debug: print what the first saved account's server returns for the inbox fetch.
            let data = (try? Data(contentsOf: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop/accounts.json"))) ?? Data()
            guard let accounts = try? JSONDecoder().decode([Account].self, from: data), let a = accounts.first,
                  let pw = Keychain.get(a.id.uuidString) else { print("no account or password"); return }
            do {
                let snap = try IMAPSession.inbox(a, pw, limit: 3)
                print("count:", snap.messages.count, "unseen:", snap.unseen)
                for m in snap.messages { print(m.uid, "|", m.sender, "|", m.subject, "|", m.preview.prefix(60)) }
            } catch { print("FAILED:", error.localizedDescription) }
            return
        }
        if args.contains("--oauthtest") {
            let sem = DispatchSemaphore(value: 0)
            Task {
                do {
                    let lb = try Loopback()
                    let port = try await lb.start()
                    let w = Task { try await lb.wait(timeout: 10) }
                    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                    p.arguments = ["-s", "http://localhost:\(port)/favicon.ico", "-o", "/dev/null", "http://localhost:\(port)/?code=abc123&state=xyz"]
                    try p.run()
                    print("loopback got:", try await w.value)
                } catch { print("loopback FAILED:", error) }
                sem.signal()
            }
            sem.wait(); return
        }
        if let i = args.firstIndex(of: "--probe"), args.count > i + 4 {   // --probe imap|smtp host port ssl|starttls
            var a = Account(preset: .custom, email: "probe@example.com", username: "probe@example.com")
            let sec: Security = args[i + 4] == "ssl" ? .ssl : .starttls
            a.imapHost = args[i + 2]; a.imapPort = Int(args[i + 3]) ?? 0; a.imapSecurity = sec
            a.smtpHost = args[i + 2]; a.smtpPort = Int(args[i + 3]) ?? 0; a.smtpSecurity = sec
            do {
                if args[i + 1] == "imap" { try IMAPSession.test(a, "wrong") }
                else { try SMTP.send(a, "wrong", from: "probe@example.com", to: ["x@example.com"], raw: Data()) }
                print("unexpected success")
            } catch { print("server said:", error.localizedDescription) }
            return
        }
        let port = args.drop(while: { $0 != "--selftest" }).dropFirst().first.flatMap { Int($0) } ?? 11430
        var a = Account(preset: .custom, email: "me@test.dev", username: "me")
        a.imapHost = "127.0.0.1"; a.imapPort = port; a.imapSecurity = .none
        a.smtpHost = "127.0.0.1"; a.smtpPort = port + 1; a.smtpSecurity = .none
        do {
            let snap = try IMAPSession.inbox(a, "pw")
            print("unseen:", snap.unseen)
            for m in snap.messages { print(m.uid, m.isRead ? "read  " : "unread", m.sender, "|", m.fromAddr, "|", m.subject, "|", m.date.map { "\($0)" } ?? "nil") }
            for m in snap.messages {
                let b = try IMAPSession.body(a, "pw", uid: m.uid)
                print("BODY \(m.uid): text=\(b.text?.prefix(60).replacingOccurrences(of: "\n", with: "\\n") ?? "nil") html=\(b.html?.prefix(40) ?? "nil") att=\(b.attachments)")
            }
            try IMAPSession.trash(a, "pw", uid: snap.messages[0].uid)
            print("trash ok")
            let raw = MIME.build(from: "me@test.dev", to: ["you@test.dev"], cc: [], subject: "Héllo wörld", body: "Hi there\nsecond line", inReplyTo: nil)
            try SMTP.send(a, "pw", from: "me@test.dev", to: ["you@test.dev"], raw: raw)
            print("smtp ok")
        } catch { print("FAILED:", error.localizedDescription); exit(1) }
    }
}
