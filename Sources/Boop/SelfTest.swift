import Foundation
import Darwin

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
            let key = Data(repeating: 0x42, count: 32)
            let chat = ChatModel(model: model, historyTestKey: key)
            chat.lines.append(.init(role: .user, text: "First question"))
            chat.lines.append(.init(role: .assistant, text: "First answer", sources: ["source-id"]))
            let firstID = chat.activeConversationID
            chat.newChat()
            chat.lines.append(.init(role: .user, text: "Second question"))
            chat.flushHistory()
            let restored = ChatModel(model: model, historyTestKey: key)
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
            let damaged = ChatModel(model: model, historyTestKey: key)
            damaged.lines.append(.init(role: .user, text: "Do not overwrite"))
            damaged.flushHistory()
            guard damaged.historyError != nil, try Data(contentsOf: url) == Data("invalid history".utf8) else {
                print("Invalid chat history was not preserved"); exit(1)
            }
            print("Chat history persistence, conversation switching and recovery OK")
        } catch { print("Chat history test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    static func acpTest(executable: String) async throws {
        let client = GeminiACPClient.shared
        var environment = ProcessInfo.processInfo.environment
        let ready = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-acp-ready-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ready) }
        environment["ACKMAIL_ACP_TEST_READY"] = ready.path
        let result = try await client.runPrompt("hello", model: "available", timeout: 10,
                                                executable: executable, environment: environment, onToken: nil)
        guard result == "current response" else { throw MailError("ACP mixed another session's response into the current one") }
        var rejected = false
        do {
            _ = try await client.runPrompt("hello", model: "unavailable", timeout: 10,
                                           executable: executable, environment: environment, onToken: nil)
        } catch { rejected = error.localizedDescription.contains("rejected by fixture") }
        guard rejected else { throw MailError("ACP ignored a rejected model selection") }
        var limited = false
        do {
            _ = try await client.runPrompt("hello", model: "oversize", timeout: 10,
                                           executable: executable, environment: environment, onToken: nil)
        } catch { limited = error.localizedDescription.contains("oversized response") }
        guard limited else { throw MailError("ACP accepted an oversized response") }
        let pending = Task {
            try await client.runPrompt("hello", model: "slow", timeout: 10,
                                       executable: executable, environment: environment, onToken: nil)
        }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: ready.path) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard FileManager.default.fileExists(atPath: ready.path) else {
            client.shutdown()
            throw MailError("ACP fixture did not start its slow request")
        }
        let started = Date()
        client.shutdown()
        guard Date().timeIntervalSince(started) < 1 else { throw MailError("ACP shutdown blocked on an active prompt") }
        do { _ = try await pending.value; throw MailError("ACP prompt survived shutdown") }
        catch let error as MailError { throw error }
        catch { }
        try? FileManager.default.removeItem(at: ready)
        let running = Task {
            try await client.runPrompt("hello", model: "slow", timeout: 10,
                                       executable: executable, environment: environment, onToken: nil)
        }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: ready.path) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard FileManager.default.fileExists(atPath: ready.path) else { client.shutdown(); throw MailError("ACP cancellation fixture did not start") }
        let queued = Task {
            try await client.runPrompt("queued", model: "available", timeout: 10,
                                       executable: executable, environment: environment, onToken: nil)
        }
        try await Task.sleep(nanoseconds: 100_000_000)
        let queuedStart = Date()
        queued.cancel()
        do { _ = try await queued.value; throw MailError("Cancelled queued ACP request succeeded") }
        catch is CancellationError { }
        guard Date().timeIntervalSince(queuedStart) < 2 else { throw MailError("Queued ACP cancellation was not prompt") }
        let runningStart = Date()
        running.cancel()
        do { _ = try await running.value; throw MailError("Cancelled active ACP request succeeded") }
        catch is CancellationError { }
        guard Date().timeIntervalSince(runningStart) < 2 else { throw MailError("Active ACP cancellation was not prompt") }
        let recovered = try await client.runPrompt("hello", model: "available", timeout: 10,
                                                   executable: executable, environment: environment, onToken: nil)
        guard recovered == "current response" else { throw MailError("ACP did not recover after cancellation") }
        client.shutdown()
        print("ACP model, session, response limits, cancellation and recovery OK")
    }

    static func cliCancellationTest(executable: String) async throws {
        var environment = ProcessInfo.processInfo.environment
        let ready = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-cli-ready-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ready) }
        environment["ACKMAIL_CLI_TEST_READY"] = ready.path
        let result = try await Assistant.cliTestRun("normal", executable: executable, environment: environment)
        guard result == "fixture response" else { throw MailError("CLI fixture response was not returned") }
        let codexResult = try await Assistant.cliTestRun("normal", engine: .codex, executable: executable, environment: environment)
        guard codexResult == "fixture response" else { throw MailError("Codex stdin fixture response was not returned") }
        for engine in [Assistant.Engine.claude, .codex] {
            var limited = false
            do { _ = try await Assistant.cliTestRun("oversize", engine: engine, executable: executable, environment: environment) }
            catch { limited = error.localizedDescription.contains("oversized response") }
            guard limited else { throw MailError("CLI accepted an oversized response") }
        }
        var closedInputEnvironment = environment
        closedInputEnvironment["ACKMAIL_CLI_TEST_CLOSE_STDIN"] = "1"
        var rejectedIncompleteInput = false
        do {
            _ = try await Assistant.cliTestRun(String(repeating: "x", count: 1_000_000), executable: executable,
                                               environment: closedInputEnvironment)
        } catch {
            rejectedIncompleteInput = error.localizedDescription.contains("complete prompt")
            if !rejectedIncompleteInput { print("CLI closed-input fixture error: \(PrivacySafeDiagnostic.error(error))") }
        }
        guard rejectedIncompleteInput else { throw MailError("CLI accepted an incomplete prompt") }
        let pending = Task { try await Assistant.cliTestRun("slow", executable: executable, environment: environment) }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: ready.path) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard FileManager.default.fileExists(atPath: ready.path) else { pending.cancel(); throw MailError("CLI fixture did not start") }
        guard let pid = Int32((try String(contentsOf: ready, encoding: .utf8)).trimmingCharacters(in: .whitespacesAndNewlines)) else {
            pending.cancel(); throw MailError("CLI fixture did not report its PID")
        }
        let started = Date()
        pending.cancel()
        do { _ = try await pending.value; throw MailError("Cancelled CLI request succeeded") }
        catch is CancellationError { }
        guard Date().timeIntervalSince(started) < 2 else { throw MailError("CLI cancellation was not prompt") }
        for _ in 0..<100 where Darwin.kill(pid, 0) == 0 {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard Darwin.kill(pid, 0) != 0 else { throw MailError("Cancelled CLI ignored termination and was not killed") }
        try? FileManager.default.removeItem(at: ready)
        let timeoutStart = Date()
        var timedOut = false
        do { _ = try await Assistant.cliTestRun("slow", executable: executable, environment: environment, timeout: 1) }
        catch { timedOut = error.localizedDescription.contains("timed out") }
        guard timedOut, Date().timeIntervalSince(timeoutStart) < 3,
              let timeoutPID = Int32((try String(contentsOf: ready, encoding: .utf8)).trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw MailError("CLI timeout did not finish promptly")
        }
        for _ in 0..<100 where Darwin.kill(timeoutPID, 0) == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        guard Darwin.kill(timeoutPID, 0) != 0 else { throw MailError("Timed-out CLI was not killed") }
        print("CLI private stdin, response limits, cancellation, timeout and forced cleanup OK")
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
            guard SummaryBudget.cleaned("Pay $200 by Friday https://example.com/offer?secret=abc#tracking").contains("Pay $200 by Friday https://example.com/offer"),
                  !SummaryBudget.cleaned("https://example.com/?secret=abc").contains("secret"),
                  SummaryBudget.isDraftLike("Subject: Hello\nDear friend"), !SummaryBudget.isDraftLike("Purpose: A pricing update") else { throw MailError("Summary input cleaning or draft rejection failed") }
            let detailed = String(repeating: "Important detail. ", count: 200)
            var singlePasses = 0
            let preserved = try await SummaryBudget.summarize(String(repeating: "x", count: 16_000), maxChunkBytes: 24_000) { _, _ in singlePasses += 1; return detailed }
            guard singlePasses == 1, preserved == detailed.trimmingCharacters(in: .whitespacesAndNewlines), preserved.utf8.count > 1200 else { throw MailError("Detailed summaries were truncated or required unnecessary model calls") }
            do {
                _ = try await SummaryBudget.summarize("tiny") { _, _ in throw SummaryBudget.Failure.contextLimit }
                print("Summary should have reported an unrecoverable error"); exit(1)
            } catch {
                guard !SummaryBudget.isContextFailure(error.localizedDescription) else { print("Raw context error leaked"); exit(1) }
            }
            let sample = """
            Purpose and Outcome
            SBI is discontinuing Yono Lite soon and moving users to Yono SBI.

            Key Details
            - Service consolidation: SBI is phasing out Yono Lite.
            - **Transition steps:** Download Yono SBI from the official store.

            ## Dates and Deadlines
            No specific deadline is provided.

            Required Next Steps
            - Visit https://example.com for details.
            """
            let blocks = SummaryBudget.parseBlocks(sample)
            guard blocks.count == 9,
                  blocks[0].kind == .heading, blocks[0].spans == [.init(text: "Purpose and Outcome", bold: true)],
                  blocks[1].kind == .paragraph,
                  blocks[2].kind == .heading, blocks[2].spans == [.init(text: "Key Details", bold: true)],
                  blocks[3].kind == .bullet, blocks[3].spans == [.init(text: "Service consolidation:", bold: true), .init(text: " SBI is phasing out Yono Lite.", bold: false)],
                  blocks[4].kind == .bullet, blocks[4].spans == [.init(text: "Transition steps:", bold: true), .init(text: " Download Yono SBI from the official store.", bold: false)],
                  blocks[5].kind == .heading, blocks[5].spans == [.init(text: "Dates and Deadlines", bold: true)],
                  blocks[6].kind == .paragraph,
                  blocks[7].kind == .heading, blocks[7].spans == [.init(text: "Required Next Steps", bold: true)],
                  blocks[8].kind == .bullet, blocks[8].spans == [.init(text: "Visit https://example.com for details.", bold: false)] else {
                print("Summary block parsing failed: \(blocks)"); exit(1)
            }
            print("Summary Unicode chunking, structured block parsing, context retries and failure handling OK")
        } catch { print("Summary test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    @MainActor
    static func queueTest() async {
        guard let port = CommandLine.arguments.last.flatMap(Int.init) else { exit(1) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-queue-test-\(UUID())")
        AppModel.testingStoreDirectory = dir
        defer { AppModel.testingStoreDirectory = nil; try? FileManager.default.removeItem(at: dir) }
        let model = AppModel()
        var account = Account(preset: .gmail, email: "sender@example.com", username: "fixture")
        account.smtpHost = "127.0.0.1"; account.smtpPort = port; account.smtpSecurity = .none
        model.accounts = [account]
        var draft = Draft(); draft.accountID = account.id; draft.to = "recipient@example.com"; draft.body = "Queue fixture"
        for attempt in 0..<2 {
            guard model.enqueue(draft, at: Date().addingTimeInterval(60)) == nil else { print("Queue fixture enqueue failed"); exit(1) }
            let id = model.scheduled.last!.id
            let index = model.scheduled.firstIndex { $0.id == id }!
            model.scheduled[index].sendAt = Date().addingTimeInterval(-1)
            await model.sendDue()
            if attempt == 0 {
                guard model.scheduled.isEmpty else { print("Accepted scheduled mail remained queued"); exit(1) }
            } else {
                guard model.scheduled.count == 1, model.scheduled[0].lastError != nil, model.scheduled[0].lastTried != nil else {
                    print("Failed scheduled mail was not retained"); exit(1)
                }
            }
        }
        await model.sendDue()
        print("Scheduled SMTP acceptance, failure retention, and duplicate prevention OK")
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
            let scheduleNow = Date()
            var sleepProbe = ScheduledMail(accountID: account.id, to: "fixture@example.com", cc: "", subject: "", body: "", inReplyTo: nil, sendAt: scheduleNow.addingTimeInterval(3600))
            guard !AppModel.scheduledDeliveryNeedsSleepAssertion([sleepProbe], pendingSendID: nil, sendingItemID: nil, now: scheduleNow),
                  AppModel.scheduledDeliveryNeedsSleepAssertion([sleepProbe], pendingSendID: sleepProbe.id, sendingItemID: nil, now: scheduleNow),
                  AppModel.scheduledDeliveryNeedsSleepAssertion([sleepProbe], pendingSendID: nil, sendingItemID: sleepProbe.id, now: scheduleNow),
                  AppModel.scheduledDeliveryNeedsSleepAssertion([sleepProbe], pendingSendID: nil, sendingItemID: nil, now: sleepProbe.sendAt) else {
                throw MailError("Scheduled delivery sleep assertion timing failed")
            }
            sleepProbe.lastTried = scheduleNow
            guard !AppModel.scheduledDeliveryNeedsSleepAssertion([sleepProbe], pendingSendID: nil, sendingItemID: nil, now: sleepProbe.sendAt) else {
                throw MailError("An attempted send kept the Mac awake")
            }
            let brokenDirectory = dir.appendingPathComponent("broken-queue", isDirectory: true)
            try FileManager.default.createDirectory(at: brokenDirectory, withIntermediateDirectories: true)
            let brokenQueue = brokenDirectory.appendingPathComponent("scheduled.json")
            let originalQueue = Data("invalid queue fixture".utf8)
            try originalQueue.write(to: brokenQueue)
            AppModel.testingStoreDirectory = brokenDirectory
            let brokenModel = AppModel(managesBackgroundMail: false)
            brokenModel.accounts = [account]
            var blockedDraft = Draft(); blockedDraft.accountID = account.id; blockedDraft.to = "recipient@example.com"; blockedDraft.body = "preserve me"
            brokenModel.draft = blockedDraft
            guard brokenModel.scheduledQueueError != nil,
                  brokenModel.enqueue(blockedDraft, at: Date().addingTimeInterval(60)) != nil else {
                throw MailError("Unreadable queue did not block scheduling")
            }
            await brokenModel.send()
            await brokenModel.sendDue()
            guard brokenModel.draft.body == blockedDraft.body, brokenModel.draftError != nil,
                  try Data(contentsOf: brokenQueue) == originalQueue else {
                throw MailError("Unreadable queue was overwritten or draft was lost")
            }
            let damagedDirectory = dir.appendingPathComponent("damaged-stores", isDirectory: true)
            try FileManager.default.createDirectory(at: damagedDirectory, withIntermediateDirectories: true)
            let damagedNames = ["accounts.json", "snoozed.json", "follow-up-reminders.json"]
            for name in damagedNames { try originalQueue.write(to: damagedDirectory.appendingPathComponent(name)) }
            try FileManager.default.createDirectory(at: damagedDirectory.appendingPathComponent("composer-draft.json"), withIntermediateDirectories: true)
            AppModel.testingStoreDirectory = damagedDirectory
            let damaged = AppModel(managesBackgroundMail: false)
            guard damaged.accountStoreError != nil, damaged.snoozedStoreError != nil,
                  damaged.followUpStoreError != nil, damaged.draftError != nil else {
                throw MailError("Unreadable workflow store was not surfaced")
            }
            do { try await damaged.addAccount(account, password: "fixture"); throw MailError("Unreadable accounts allowed setup") }
            catch let error as MailError where error.localizedDescription.contains("Account settings") { }
            damaged.accounts = [account]
            let snoozeProbe = MailMessage(accountID: account.id, uid: 1, mailbox: "INBOX", role: .inbox,
                fromName: "Fixture", fromAddr: "fixture@example.com", subject: "Fixture", date: Date(), isRead: false,
                messageID: "<fixture>", preview: "")
            damaged.snooze(snoozeProbe, until: Date().addingTimeInterval(60))
            var sentProbe = snoozeProbe; sentProbe.role = .sent
            damaged.setFollowUpReminder(sentProbe, after: 60)
            damaged.removeAccount(account)
            damaged.flushComposerDraft()
            guard damaged.accounts.count == 1, damaged.snoozed.isEmpty, damaged.followUpReminders.isEmpty else {
                throw MailError("Unreadable workflow store allowed mutation")
            }
            for name in damagedNames where try Data(contentsOf: damagedDirectory.appendingPathComponent(name)) != originalQueue {
                throw MailError("Unreadable workflow store was overwritten")
            }
            AppModel.testingStoreDirectory = dir
            let message = MailMessage(accountID: account.id, uid: 1, mailbox: "INBOX", role: .inbox,
                                      fromName: "Fixture", fromAddr: "fixture@example.com", subject: "Hello",
                                      date: nil, isRead: false, messageID: "<fixture>", preview: "")
            var indexBefore: [String: MailMessage] = [:]
            for uid in UInt32(1)...60 {
                var item = message; item.uid = uid; indexBefore[item.id] = item
            }
            var indexAfter = indexBefore
            var newIndexMessage = message; newIndexMessage.uid = 61
            indexAfter[newIndexMessage.id] = newIndexMessage
            guard AppModel.changedIndexMessages(indexAfter, since: indexBefore).map(\.id) == [newIndexMessage.id],
                  AppModel.changedIndexMessages(indexAfter, since: indexAfter).isEmpty else {
                throw MailError("A small inbox update was not selected for indexing")
            }
            let old: [UUID: [FolderRole: [UInt32: MailMessage]]] = [account.id: [.inbox: [1: message]]]
            try JSONEncoder().encode([account]).write(to: dir.appendingPathComponent("accounts.json"))
            try JSONEncoder().encode(old).write(to: dir.appendingPathComponent("cache.json"))
            try JSONEncoder().encode([account.id: UInt32(0)]).write(to: dir.appendingPathComponent("inbox-watermarks.json"))
            let model = AppModel()
            model.chat = ChatModel(model: model, historyTestKey: Data(repeating: 0x42, count: 32))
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
            guard model.enqueue(draft, at: .distantPast) != nil,
                  model.enqueue(draft, at: Date(timeIntervalSince1970: .infinity)) != nil,
                  model.scheduled.isEmpty else {
                print("Invalid schedule time entered queue"); exit(1)
            }
            guard model.enqueue(draft, at: Date().addingTimeInterval(3600)) == nil, let queued = model.scheduled.first else {
                print("Queue failed"); exit(1)
            }
            model.restoreScheduled(queued)
            guard model.scheduled.isEmpty, model.draft.to == draft.to, model.draft.body == draft.body, model.draft.html == draft.html, model.draft.bcc == draft.bcc, model.draft.attachments == draft.attachments, model.detail == .compose else {
                print("Draft restoration failed"); exit(1)
            }
            model.flushComposerDraft()
            let savedDraftURL = dir.appendingPathComponent("composer-draft.json")
            let savedDraft = try JSONDecoder().decode(Draft.self, from: Data(contentsOf: savedDraftURL))
            let recovered = AppModel()
            guard savedDraft.to == draft.to, savedDraft.attachments == draft.attachments,
                  recovered.draft.to == draft.to, recovered.draft.html == draft.html else {
                print("Composer draft did not survive restart"); exit(1)
            }
            recovered.compose()
            guard recovered.draft.body == draft.body, recovered.detail == .compose else {
                print("Compose replaced the recovered draft"); exit(1)
            }
            var readerMessage = message
            readerMessage.uid = 101; readerMessage.isRead = true; readerMessage.messageID = "<old-reader@example>"
            defer { do { try OfflineBodyStore.remove(accountID: account.id) } catch { StorageDiagnostics.record(StorageFailure(.offlineBody, error: error)) } }
            try OfflineBodyStore.write(Data("Message-ID: <old-reader@example>\r\nContent-Type: text/plain\r\n\r\nOld body".utf8), for: readerMessage.id, accountID: account.id)
            model.open(readerMessage)
            for _ in 0..<100 where model.bodyLoading { try await Task.sleep(nanoseconds: 10_000_000) }
            guard model.body?.text?.contains("Old body") == true else { throw MailError("Offline reader did not open cached text") }
            readerMessage.messageID = "<new-reader@example>"
            try OfflineBodyStore.write(Data("Message-ID: <new-reader@example>\r\nContent-Type: text/plain\r\n\r\nNew body".utf8), for: readerMessage.id, accountID: account.id)
            model.open(readerMessage)
            guard model.body == nil else { throw MailError("Reader reused another message's parsed body") }
            for _ in 0..<100 where model.bodyLoading { try await Task.sleep(nanoseconds: 10_000_000) }
            guard model.body?.text?.contains("New body") == true else { throw MailError("Reader identity recovery failed") }
            model.open(readerMessage)
            guard model.body?.text?.contains("New body") == true, !model.bodyLoading else { throw MailError("Repeated reader open was not immediate") }
            let other = Account(preset: .custom, email: "other-scope@example.net", username: "other")
            model.accounts = [account, other]
            model.chat.selectedAccountIDs = [account.id]
            guard model.agentAccountScope("").accounts.map(\.id) == [account.id],
                  model.agentAccountScope(other.email).error != nil,
                  model.agentAccountScope("all").accounts.map(\.id) == [account.id] else { throw MailError("Selected account scope escaped") }
            model.chat.prepareRequestScope()
            model.chat.busy = true
            model.chat.selectedAccountIDs = [other.id]
            guard model.agentAccountScope("").accounts.map(\.id) == [account.id],
                  !model.agentPrompt(transcript: []).contains(other.email) else { throw MailError("In-flight scope changed with sidebar selection") }
            model.chat.busy = false
            model.chat.lines.append(ChatModel.Line(role: .user, text: "Scope fixture"))
            let previousConversation = model.chat.activeConversationID
            model.chat.prepareRequestScope()
            guard model.chat.lines.isEmpty, model.chat.activeConversationID != previousConversation else { throw MailError("Account switch reused prior conversation context") }
            model.chat.selectedAccountIDs = [UUID()]
            guard model.agentAccountScope("").accounts.isEmpty, model.agentAccountScope("").error != nil else { throw MailError("Removed selected account fell back to all") }
            model.chat.selectedAccountIDs = nil
            guard model.agentAccountScope("").accounts.count == 2,
                  model.agentAccountScope(other.email).accounts.map(\.id) == [other.id] else { throw MailError("All-account scope cannot narrow correctly") }
            let third = Account(preset: .custom, email: "third-scope@example.net", username: "third")
            model.accounts = [account, other, third]
            model.chat.selectedAccountIDs = [account.id, other.id]
            guard Set(model.agentAccountScope("").accounts.map(\.id)) == Set([account.id, other.id]),
                  model.agentAccountScope(third.email).error != nil,
                  !model.agentPrompt(transcript: []).contains(third.email) else { throw MailError("Multi-account scope escaped") }
            let calendarRefusal = await model.agentRunText("list_apple_calendar", [:])
            guard calendarRefusal.contains("requires an explicit request") else { throw MailError("System calendar read escaped request intent") }
            let encodedScope = try JSONEncoder().encode(AssistantAccountScope(accountIDs: [account.id, other.id]))
            let decodedScope = try JSONDecoder().decode(AssistantAccountScope.self, from: encodedScope)
            guard decodedScope.allows(account.id), decodedScope.allows(other.id), !decodedScope.allows(third.id) else { throw MailError("Multi-account scope did not round trip") }
            model.chat.selectedAccountIDs = nil
            model.accounts = [account, other]
            var review = AssistantScheduleRequest(accountID: account.id, to: "recipient@example.com", subject: "Edited subject", body: "Edited body", sendAt: Date().addingTimeInterval(86400), scope: AssistantAccountScope(accountID: account.id), requestedTime: true)
            guard review.validation(accounts: model.accounts) == nil, let arguments = review.arguments(accounts: model.accounts) else { throw MailError("Valid schedule review rejected") }
            review.accountID = other.id
            guard review.validation(accounts: model.accounts) != nil else { throw MailError("Schedule escaped selected sender scope") }
            review.accountID = account.id; review.to = "recipient@example.com\r\nBcc: hidden@example.com"
            guard review.validation(accounts: model.accounts) != nil else { throw MailError("Schedule accepted header injection") }
            review.to = "recipient@example.com"; review.sendAt = .distantPast
            guard review.validation(accounts: model.accounts) != nil else { throw MailError("Schedule accepted past time") }
            review.sendAt = Date().addingTimeInterval(86400); review.body = " "
            guard review.validation(accounts: model.accounts) != nil else { throw MailError("Schedule accepted empty body") }
            let deniedSchedule = await model.agentRunText("schedule_send", arguments)
            guard deniedSchedule.hasPrefix("Approval required"), model.scheduled.isEmpty else { throw MailError("Scheduling bypassed approval") }
            let token = model.makeAgentApproval("schedule_send", arguments)
            let scheduledResult = await model.agentRunText("schedule_send", arguments, approval: token)
            guard scheduledResult.hasPrefix("Scheduled"), let approved = model.scheduled.first,
                  approved.subject == "Edited subject", approved.body == "Edited body", approved.accountID == account.id else { throw MailError("Schedule did not persist approved fields") }
            let replay = await model.agentRunText("schedule_send", arguments, approval: token)
            guard replay.hasPrefix("Approval required"), model.scheduled.count == 1 else { throw MailError("Approval replay duplicated a send") }
            let wrongArguments: [String: Any] = ["account": account.email, "to": "changed@example.com", "subject": "Changed", "body": "changed"]
            let mismatched = await model.agentRunText("send_email", wrongArguments, approval: model.makeAgentApproval("schedule_send", arguments))
            guard mismatched.hasPrefix("Approval required") else { throw MailError("Approval was reused for a different operation") }
            let deniedCancel = await model.agentRunText("cancel_scheduled", ["id": approved.id.uuidString, "approved": true])
            guard deniedCancel.hasPrefix("Approval required"), model.scheduled.count == 1 else { throw MailError("Tool JSON granted itself approval") }
            let listing = await model.agentRunText("list_mail_activity", [:])
            guard listing.contains("Edited subject"), listing.contains("Scheduled sends (1)") else { throw MailError("Assistant cannot inspect its own queue") }
            model.chat.selectedAccountIDs = [other.id]
            guard !(await model.agentRunText("list_scheduled", [:])).contains("Edited subject") else { throw MailError("Scheduled listing escaped account scope") }
            model.chat.selectedAccountIDs = nil
            let cancellation: [String: Any] = ["id": approved.id.uuidString]
            _ = await model.agentRunText("cancel_scheduled", cancellation, approval: model.makeAgentApproval("cancel_scheduled", cancellation))
            guard model.scheduled.isEmpty else { throw MailError("Approved queue cancellation failed") }
            let contextToken = AssistantActionApproval(name: "mark_read", arguments: [:], scope: AssistantAccountScope(accountID: account.id), context: "original")
            guard !contextToken.consume(name: "mark_read", arguments: [:], scope: AssistantAccountScope(accountID: other.id), context: "original"),
                  !contextToken.consume(name: "mark_read", arguments: [:], scope: AssistantAccountScope(accountID: account.id), context: "changed") else { throw MailError("Approval crossed scope or changed context") }
            let expired = AssistantActionApproval(name: "mark_read", arguments: [:], scope: AssistantAccountScope(accountID: nil), context: "same", now: Date().addingTimeInterval(-121))
            guard !expired.consume(name: "mark_read", arguments: [:], scope: AssistantAccountScope(accountID: nil), context: "same") else { throw MailError("Expired approval accepted") }
            model.accounts = [account]; model.filter = nil
            print("Account isolation, frozen scope, separate conversations and approved schedule persistence OK")
            model.showActionNotice("First")
            try await Task.sleep(nanoseconds: 1_000_000_000)
            model.showActionNotice("Second")
            try await Task.sleep(nanoseconds: 1_700_000_000)
            guard model.actionNotice == "Second" else { print("Older notice dismissed a newer one"); exit(1) }
            try await Task.sleep(nanoseconds: 1_000_000_000)
            guard model.actionNotice == nil else { print("Notice did not dismiss"); exit(1) }
            print("Cache migration, inbox navigation, snooze, reminders, queue restoration and notice timing OK")
        } catch { print("Model test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    @MainActor
    static func reviewTest() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-review-fixture-\(UUID().uuidString)")
        let defaults = UserDefaults.standard
        let previousPrivacy = defaults.object(forKey: "assistantReadsBodies")
        var account = Account(preset: .custom, email: "review-fixture@example.com", username: "fixture")
        account.imapHost = "127.0.0.1"; account.imapPort = 11441; account.imapSecurity = .none
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            AppModel.testingStoreDirectory = directory
            defer {
                AppModel.testingStoreDirectory = nil
                do { try OfflineBodyStore.remove(accountID: account.id) } catch { StorageDiagnostics.record(StorageFailure(.offlineBody, error: error)) }
                try? FileManager.default.removeItem(at: directory)
                if let previousPrivacy { defaults.set(previousPrivacy, forKey: "assistantReadsBodies") } else { defaults.removeObject(forKey: "assistantReadsBodies") }
            }
            let unrelated = MailMessage(accountID: account.id, uid: 999999, mailbox: "INBOX", role: .inbox,
                fromName: "Unrelated", fromAddr: "unrelated@example.test", subject: "Must not enter filtered review",
                date: Date(), isRead: false, messageID: "<unrelated@example.test>", preview: "")
            let seed: [UUID: [FolderRole: [UInt32: MailMessage]]] = [account.id: [.inbox: [unrelated.uid: unrelated]]]
            try JSONEncoder().encode([account]).write(to: directory.appendingPathComponent("accounts.json"))
            try JSONEncoder().encode(seed).write(to: directory.appendingPathComponent("cache.json"))
            let model = AppModel()
            try await Task.sleep(nanoseconds: 200_000_000)
            model.accounts = [account]
            model.folders[account.id] = [Folder(name: "INBOX", role: .inbox)]
            model.assistantReadsBodies = true
            let result = await model.agentRunText("review_mail", ["query": "from:sender", "limit": 2])
            guard result.components(separatedBy: "Verified message content").count == 3,
                  result.contains("End of message.\nHello"), !result.contains("App activity:"),
                  !result.contains("Scheduled sends"), !result.contains("Could not read") else { throw MailError("Review stopped at headers or omitted app activity: \(String(result.prefix(500)))") }
            model.draft.accountID = account.id
            model.draft.body = "DRAFT_PRIVACY_SENTINEL"
            let activity = await model.agentRunText("list_mail_activity", [:])
            let drafts = await model.agentRunText("list_drafts", [:])
            guard !activity.contains("DRAFT_PRIVACY_SENTINEL"), drafts.contains("DRAFT_PRIVACY_SENTINEL") else { throw MailError("Generic activity disclosed draft body or explicit draft access broke") }
            let sparseReview = await model.agentRunText("review_mail", ["query": "from:sender", "limit": 40, "unread_only": true])
            guard !sparseReview.contains("Must not enter filtered review") else { throw MailError("Filtered review included unrelated cached mail") }
            model.assistantReadsBodies = false
            let privateResult = await model.agentRunText("review_mail", ["query": "from:sender", "limit": 2])
            guard !privateResult.contains("End of message.\nHello"), privateResult.contains("turned off") else { throw MailError("Mail review bypassed body privacy") }
            for tool in AssistantCapabilities.critical {
                let denied = await model.agentRunText(tool, ["approved": true])
                guard denied.hasPrefix("Approval required") else { throw MailError("Missing execution approval gate for \(tool)") }
            }
            let priorLabels = model.labels(for: unrelated)
            let labelArgs: [String: Any] = ["id": unrelated.id, "labels": ["Fault fixture"]]
            setenv("BOOP_FAULT", "fail-directory-fsync", 1)
            let refusedLabels = await model.agentRunText("set_message_labels", labelArgs, approval: model.makeAgentApproval("set_message_labels", labelArgs))
            unsetenv("BOOP_FAULT")
            guard refusedLabels.hasPrefix("Could not update labels"), model.labels(for: unrelated) == priorLabels else {
                throw MailError("Failed label persistence was reported as success or changed live state")
            }
            let restoreArgs: [String: Any] = ["id": unrelated.id, "labels": priorLabels]
            let restoredLabels = await model.agentRunText("set_message_labels", restoreArgs, approval: model.makeAgentApproval("set_message_labels", restoreArgs))
            guard restoredLabels.hasPrefix("Local message labels updated") else { throw MailError("Label persistence did not recover") }
            model.chat = ChatModel(model: model, historyTestKey: Data(repeating: 0x42, count: 32))
            model.chat.lines.append(ChatModel.Line(role: .user, text: "Private history fixture"))
            model.chat.clearHistory()
            guard model.chat.history.isEmpty, model.chat.lines.isEmpty, model.chat.historyError == nil else {
                throw MailError("History clear left live or queued history behind")
            }
            model.chat.lines.append(ChatModel.Line(role: .user, text: "Fresh conversation"))
            model.chat.flushHistory()
            let restored = ChatModel(model: model, historyTestKey: Data(repeating: 0x42, count: 32))
            guard restored.history.count == 1, !restored.lines.contains(where: { $0.text.contains("Private history fixture") }) else {
                throw MailError("Cleared history was resurrected")
            }
            print("Mail review excludes incidental activity; explicit listings respect body privacy and native tool gates OK")
        } catch { print("Review test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    static func featureTest() {
        do {
            guard !AssistantCapabilities.needsBriefing("Do not review my mail. Explain what an action plan means."),
                  !AssistantCapabilities.needsBriefing("Review my mail for today and give me a plan"),
                  !AssistantCapabilities.needsBriefing("Review my mail from last month"),
                  AssistantCapabilities.critical.contains("send_email"),
                  AssistantCapabilities.critical.contains("respond_to_invitation"),
                  AssistantCapabilities.readOnly.isDisjoint(with: AssistantCapabilities.critical) else { throw MailError("Assistant capability or briefing policy failed") }
            guard Set(AssistantCommand.catalog.map(\.tool)).isSuperset(of: AssistantCapabilities.all),
                  AssistantCommand.resolve("/search invoices from last week")?.details == "invoices from last week",
                  AssistantCommand.resolve("/unknown_command") == nil,
                  AssistantCommand.matches("/sche").contains(where: { $0.name == "schedule" }),
                  AssistantCommand.matches("/search invoices").isEmpty,
                  AssistantCommand.resolve("/send")?.command.requiresApproval == true else { throw MailError("Slash command coverage, parsing or approval policy failed") }
            let codexQuota = AssistantQuotaReader.windows(Data(#"{"rate_limit":{"primary_window":{"used_percent":42,"reset_at":1800000000},"secondary_window":{"used_percent":12,"reset_after_seconds":60}}}"#.utf8), engine: .codex)
            let claudeQuota = AssistantQuotaReader.windows(Data(#"{"five_hour":{"utilization":25,"resets_at":"2026-11-15T09:00:00.000Z"},"seven_day":{"utilization":65}}"#.utf8), engine: .claude)
            guard codexQuota.count == 2, codexQuota[0].usedPercent == 42, codexQuota[1].reset != nil,
                  claudeQuota.count == 2, claudeQuota[0].reset != nil,
                  AssistantQuotaReader.windows(Data(#"{"rate_limit":{"primary_window":{"used_percent":101}}}"#.utf8), engine: .codex).isEmpty else { throw MailError("Provider quota decoding failed") }
            let quota = AssistantProviderNotice.parse("OpenAI Codex v1\nworkdir: /private/test\nsandbox: read-only\napproval: never\nERROR: usage limit reached; resets at 3:00 PM UTC")
            guard AssistantProviderNotice.parse(AssistantProviderNotice.parse("Usage limit reached; resets 7pm UTC").message).kind == .limit,
                  AssistantProviderNotice.isFailureResponse("You've hit your limit · resets 7pm"),
                  AssistantProviderNotice.isFailureResponse("⚠ Individual quota reached. Resets in 137h."),
                  AssistantProviderNotice.parse("⚠ Individual quota reached. Resets in 137h.").kind == .limit,
                  !AssistantProviderNotice.isFailureResponse("Your email discusses rate limits."),
                  quota.kind == .limit, quota.reset?.contains("3:00 PM UTC") == true,
                  !quota.message.contains("workdir"),
                  AssistantProviderNotice.parse("HTTP 429: Too many requests\nRetry after 60 seconds").kind == .limit,
                  AssistantProviderNotice.parse("Invalid API key").kind == .authentication,
                  !AssistantProviderNotice.parse("OpenAI Codex v1\nworkdir: /private/test\nsandbox: read-only\napproval: never").message.contains("/private") else { throw MailError("Provider warning sanitization failed") }
            guard AppLanguage.resolved("de") == "de", AppLanguage.locale(for: "de").language.languageCode?.identifier == "de" else { throw MailError("German language selection fell back to English") }
            let generated = ScheduleDrafting.merging(["to": "alex@example.com", "body": "Keep this exact text"], response: "```json\n{\"to\":\"wrong@example.net\",\"subject\":\"Proposal review\",\"body\":\"Changed\",\"scheduled_at\":\"2026-12-01T09:00:00+05:30\"}\n```", allowedRecipients: ["alex@example.com"])
            guard generated["to"] as? String == "alex@example.com", generated["body"] as? String == "Keep this exact text",
                  generated["subject"] as? String == "Proposal review", generated["scheduled_at"] != nil,
                  !ScheduleDrafting.needsDraft(generated) else { throw MailError("Schedule autofill overwrote explicit details or missed subject/time") }
            let unknown = ScheduleDrafting.merging([:], response: "{\"to\":\"invented@example.com\",\"account\":\"other@example.net\",\"subject\":\"Hello\",\"body\":\"Review please\",\"scheduled_at\":\"invalid\"}", allowedRecipients: [])
            guard unknown["to"] == nil, unknown["account"] == nil, unknown["scheduled_at"] == nil,
                  ScheduleDrafting.needsDraft(unknown),
                  ScheduleDrafting.merging(["subject": "Keep"], response: "unparseable", allowedRecipients: [])["subject"] as? String == "Keep" else { throw MailError("Schedule autofill accepted invented recipient, sender or invalid date") }
            let relative = ScheduleDrafting.merging(["minutes_from_now": 30], response: "{\"scheduled_at\":\"2026-12-01T09:00:00Z\"}", allowedRecipients: [])
            guard relative["scheduled_at"] == nil else { throw MailError("AI overwrote explicit relative schedule") }
            let longBody = String(repeating: "🌍", count: 8100)
            guard AssistantBodyPage.render(longBody, offset: nil).contains("offset 8000"),
                  AssistantBodyPage.render(longBody, offset: 8000).hasSuffix(String(repeating: "🌍", count: 100)),
                  AssistantBodyPage.render("Test", offset: .nan).hasSuffix("Test"),
                  ChatModel.requestsNewSchedule("Schedule an email tomorrow"),
                  !ChatModel.requestsNewSchedule("Show my scheduled emails") else { throw MailError("Body pagination or scheduling intent failed") }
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
            let own: Set<String> = ["me@example.com"]
            var cacheFixture = MailMessage(accountID: fixtureAccount.id, uid: 97, mailbox: "INBOX", role: .inbox,
                fromName: "Person", fromAddr: "person@example.com", subject: "invoice",
                date: nil, isRead: false, messageID: "<cache>", preview: "")
            guard MailClassification.smartLabels(for: cacheFixture).contains(.finance) else { throw MailError("Invoice label missing") }
            var otherCopy = cacheFixture
            otherCopy.uid = 96; otherCopy.mailbox = "Archive"; otherCopy.role = .archive
            guard MailClassification.smartLabels(for: otherCopy) == MailClassification.smartLabels(for: cacheFixture),
                  otherCopy.smartCategory == cacheFixture.smartCategory else { throw MailError("Identical message classification differs across folders") }
            cacheFixture.subject = "nothing"
            guard !MailClassification.smartLabels(for: cacheFixture).contains(.finance) else { throw MailError("Equal-length message edit reused stale classification") }
            var delivery = MailMessage(accountID: fixtureAccount.id, uid: 98, mailbox: "INBOX", role: .inbox,
                fromName: "Mail Delivery Subsystem", fromAddr: "mailer-daemon@example.com", subject: "Delivery Status Notification (Failure)",
                date: Date(), isRead: false, messageID: "<delivery>", preview: "", autoSubmitted: "auto-replied")
            guard MailClassification.importanceReason(delivery, ownAddresses: own) != nil else { throw MailError("Delivery failure missing from attention") }
            delivery.subject = "Delivery Status Notification (Delay)"
            guard MailClassification.importanceReason(delivery, ownAddresses: own) != nil else { throw MailError("Delivery delay missing from attention") }
            delivery.fromAddr = "person@example.com"
            guard MailClassification.importanceReason(delivery, ownAddresses: own) == nil else { throw MailError("Unverified delivery notice marked important") }
            delivery.subject = "test"; delivery.preview = "testing"
            guard !MailClassification.requestsReply(delivery) else { throw MailError("Test message suggested as follow-up") }
            delivery.preview = "https://example.com/?source=mail"
            guard !MailClassification.requestsReply(delivery) else { throw MailError("URL query mistaken for a question") }
            delivery.subject = "Warranty claim"; delivery.preview = "Could you please confirm the next step?"
            guard MailClassification.requestsReply(delivery) else { throw MailError("Direct question not recognized as follow-up") }
            var personal = MailMessage(accountID: fixtureAccount.id, uid: 99, mailbox: "INBOX", role: .inbox,
                fromName: "Sally", fromAddr: "sally@example.com", subject: "Salesforce rollout", date: nil,
                isRead: false, messageID: "<personal>", preview: "Can you please review the migration?", toAddresses: "me@example.com")
            guard personal.smartCategory == .primary, MailClassification.importanceReason(personal, ownAddresses: own) != nil else {
                throw MailError("Personal request misclassified as promotion or ignored")
            }
            personal.toAddresses = "someone-else@example.com"
            guard MailClassification.importanceReason(personal, ownAddresses: own) == nil else { throw MailError("Request to someone else marked important") }
            personal.toAddresses = "me@example.com"; personal.autoSubmitted = "auto-generated"
            guard personal.smartCategory == .updates, MailClassification.importanceReason(personal, ownAddresses: own) == nil else { throw MailError("Automatic request marked important") }
            personal.providerFlagged = true
            guard MailClassification.importanceReason(personal, ownAddresses: own) != nil else { throw MailError("Provider star ignored") }
            personal.providerFlagged = nil; personal.autoSubmitted = nil
            personal.listID = "newsletter.example.com"; personal.subject = "Black Friday discount"
            guard personal.smartCategory == .promotions, MailClassification.importanceReason(personal, ownAddresses: own) == nil else { throw MailError("Promotional list misclassified") }
            personal.subject = "Engineering weekly digest"
            guard personal.smartCategory == .updates else { throw MailError("Non-promotional list forced into promotions") }
            personal.subject = "Your verification code"
            guard personal.smartCategory == .updates else { throw MailError("List headers hid transactional mail") }
            guard OnboardingStep.restored(-1) == .accounts, OnboardingStep.restored(999) == .accounts else { throw MailError("Invalid onboarding progress was not recovered") }
            let discoveryDir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-discovery-\(UUID())")
            try FileManager.default.createDirectory(at: discoveryDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: discoveryDir) }
            let executable = discoveryDir.appendingPathComponent("codex")
            try FileManager.default.createDirectory(at: executable, withIntermediateDirectories: true)
            guard Assistant.executablePath(named: "codex", directories: [discoveryDir.path]) == nil else { throw MailError("Executable directory detected as AI tool") }
            try FileManager.default.removeItem(at: executable)
            try Data("fixture, never executed".utf8).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: executable.path)
            guard Assistant.executablePath(named: "codex", directories: [discoveryDir.path]) == nil else { throw MailError("Non-executable tool was detected") }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            guard Assistant.executablePath(named: "codex", directories: [discoveryDir.path]) == executable.path else { throw MailError("Installed tool not discovered") }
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
            var oldOrganization = try JSONSerialization.jsonObject(with: JSONEncoder().encode(organization)) as! [String: Any]
            oldOrganization.removeValue(forKey: "importanceOverrides")
            let legacyOrganization = try JSONDecoder().decode(MailOrganization.self, from: JSONSerialization.data(withJSONObject: oldOrganization))
            guard legacyOrganization.importanceOverrides == nil else { throw MailError("Legacy sorting preferences did not migrate") }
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
            guard BrandLogoStore.registrableDomain(fromEmail: "name@mail.example.com") == "example.com",
                  BrandLogoStore.registrableDomain(fromEmail: "name@127.0.0.1") == nil,
                  BrandLogoStore.registrableDomain(fromEmail: "name@example.com?redirect=localhost") == nil,
                  BrandLogoStore.isValidLogoDomain("example.xn--p1ai"),
                  !BrandLogoStore.isValidLogoDomain("example.com/../../private"),
                  !BrandLogoStore.isValidLogoDomain("example..com") else {
                throw MailError("Untrusted sender logo domain validation failed")
            }
            var avatarRevision = AvatarLoadRevision()
            guard Assistant.Engine(rawValue: "ollama") == nil,
                  !Assistant.Engine.allCases.contains(where: { $0.rawValue == "ollama" }) else {
                throw MailError("Removed AI provider remains selectable")
            }
            let handshakeOutput = MCPHandshakeOutput()
            guard handshakeOutput.append(Data([1, 2]), limit: 3),
                  !handshakeOutput.append(Data([3, 4]), limit: 3),
                  handshakeOutput.snapshot().0 == Data([1, 2]), handshakeOutput.snapshot().1 else {
                throw MailError("MCP handshake output limit failed")
            }
            let probeDir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-mcp-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: probeDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: probeDir) }
            func probe(_ name: String, _ script: String, timeout: TimeInterval = 5) throws -> (Bool, String) {
                let url = probeDir.appendingPathComponent(name)
                try ("#!/bin/sh\n" + script + "\n").write(to: url, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
                return MCPHandshakeProbe.run(exePath: url.path, timeout: timeout)
            }
            let normal = try probe("normal", "cat >/dev/null; printf '%s\\n' '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"tools\":[{}]}}'")
            let wrongID = try probe("wrong-id", "cat >/dev/null; printf '%s\\n' '{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"tools\":[{}]}}'")
            let oversized = try probe("oversized", "cat >/dev/null; head -c 3145728 /dev/zero")
            let start = Date()
            let stuck = try probe("stuck", "trap '' TERM; cat >/dev/null; exec /bin/sleep 30", timeout: 0.5)
            guard normal.0, !wrongID.0, !oversized.0, oversized.1.contains("size limit"), !stuck.0, Date().timeIntervalSince(start) < 4 else {
                throw MailError("MCP handshake subprocess handling failed: normal=\(normal), wrongID=\(wrongID), oversized=\(oversized), stuck=\(stuck)")
            }
            let firstAvatar = avatarRevision.begin()
            let latestAvatar = avatarRevision.begin()
            guard !avatarRevision.isCurrent(firstAvatar), avatarRevision.isCurrent(latestAvatar) else {
                throw MailError("Stale avatar lookup was not invalidated")
            }
            let renderer = HTMLView.Coordinator()
            renderer.sourceHTML = "first"
            renderer.allowedImages = true
            renderer.renderGeneration = 1
            renderer.allowedImages = false
            renderer.renderGeneration = 2
            guard renderer.finishSanitizing("old", labels: [:], source: "first", generation: 1) == nil,
                  let safeDocument = renderer.finishSanitizing("first sanitized", labels: [:], source: "first", generation: 2),
                  safeDocument.contains("img-src data:"), !safeDocument.contains("img-src https:") else {
                throw MailError("Stale mail render bypassed remote-image settings")
            }
            renderer.sourceHTML = "second"
            renderer.renderGeneration = 3
            guard renderer.finishSanitizing("old", labels: [:], source: "first", generation: 2) == nil,
                  renderer.finishSanitizing("new", labels: [:], source: "second", generation: 3)?.contains("new") == true else {
                throw MailError("Stale mail render replaced the current message")
            }
            let historyDir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-history-test-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: historyDir) }
            let historyURL = historyDir.appendingPathComponent("history.json")
            let historyTestKey = Data(repeating: 0x42, count: 32)
            try ChatHistoryFileStore.write(Data("first".utf8), to: historyURL, overrideKeyData: historyTestKey)
            try ChatHistoryFileStore.write(Data("second".utf8), to: historyURL, overrideKeyData: historyTestKey)
            let savedHistory = try ChatHistoryFileStore.read(from: historyURL, overrideKeyData: historyTestKey)
            let rawDisk = try Data(contentsOf: historyURL)
            let permissions = (try FileManager.default.attributesOfItem(atPath: historyURL.path)[.posixPermissions] as? NSNumber)?.intValue
            guard savedHistory == Data("second".utf8), rawDisk != savedHistory, permissions == 0o600 else {
                print("Private history storage failed"); exit(1)
            }
            let legacyHistory = Data("{\"conversations\":[]}".utf8)
            let legacyURL = historyDir.appendingPathComponent("legacy.json")
            try legacyHistory.write(to: legacyURL)
            var migrationFailed = false
            do {
                _ = try ChatHistoryFileStore.read(from: legacyURL, overrideKeyData: Data(repeating: 0x42, count: 10))
            } catch { migrationFailed = true }
            guard migrationFailed, try Data(contentsOf: legacyURL) == legacyHistory else {
                throw MailError("Failed history migration was ignored or damaged the original")
            }
            let cachedMessage = Data("Message-ID: <cached@example>\r\nSubject: Hi\r\n\r\nHello".utf8)
            let cacheAccount = UUID()
            guard OfflineBodyStore.cacheKey(for: "abc", accountID: cacheAccount).hasSuffix(".eml"),
                  OfflineBodyStore.cacheKey(for: "abc", accountID: cacheAccount) != OfflineBodyStore.cacheKey(for: "abc", accountID: UUID()),
                  OfflineBodyStore.matches(cachedMessage, expectedMessageID: "<cached@example>"),
                  !OfflineBodyStore.matches(cachedMessage, expectedMessageID: "<other@example>") else {
                print("Offline message identity check failed"); exit(1)
            }
            guard !OfflineBodyStore.matches(Data("Message-ID: <cached@example>.other\r\n\r\nWrong".utf8), expectedMessageID: "<cached@example>"),
                  !OfflineBodyStore.matches(Data("Subject: Missing identity\r\n\r\nText".utf8), expectedMessageID: "<cached@example>") else {
                throw MailError("Reader identity accepted a partial or missing Message-ID")
            }
            guard OfflineBodyStore.matches(Data("Subject: Folded\r\nMessage-ID:\r\n \t<folded@example>\r\n\r\nText".utf8), expectedMessageID: "<folded@example>"),
                  !OfflineBodyStore.matches(Data("Subject: No ID\r\n\r\nMessage-ID: <forged@example>".utf8), expectedMessageID: "<forged@example>") else {
                throw MailError("Folded header handling or body/header separation failed")
            }
            let tracking = "<img width='1' height='1' src='https://tracker.example/pixel'><img src='https://images.example/photo.png'>"
            guard MailLinkPrivacy.displayedDestinationMismatch("paypal.com/login", destination: URL(string: "https://evil.example/")!),
                  !MailLinkPrivacy.displayedDestinationMismatch("paypal.com/login", destination: URL(string: "https://www.paypal.com/login")!),
                  !MailLinkPrivacy.displayedDestinationMismatch("Read this message", destination: URL(string: "https://evil.example/")!) else {
                throw MailError("Reader link destination comparison failed")
            }
            let cleanedHTML = MailLinkPrivacy.removingTrackingPixels(from: tracking)
            let blocked = HTMLView.document(sanitizedHTML: cleanedHTML, allowImages: false)
            let allowed = HTMLView.document(sanitizedHTML: cleanedHTML, allowImages: true)
            guard !cleanedHTML.contains("tracker.example"), cleanedHTML.contains("images.example"),
                  blocked.contains("img-src data:"), !blocked.contains("img-src https:"),
                  allowed.contains("img-src https: http: data:"), allowed.contains("default-src 'none'") else {
                throw MailError("Reader image/privacy document policy regressed")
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
            let quoted = "ORGANIZER;CN=\"Team: West\":mailto:organizer@example.com"
            guard let separator = MailCalendarIndex.contentSeparator(in: quoted),
                  String(quoted[quoted.index(after: separator)...]) == "mailto:organizer@example.com" else {
                print("Quoted calendar parameter parsing failed"); exit(1)
            }
            let response = calendarMessage(4, Date(timeIntervalSince1970: 400))
            let responseData = invitation(response, "UID:event-1\r\nSEQUENCE:9\r\nDTSTART:20261110T180000Z\r\nSUMMARY:Reply", method: "REPLY")
            let withResponse = MailCalendarIndex.events(in: [oldInvite, update, response], suppliedBodies: bodies.merging([response.id: responseData]) { _, new in new })
            guard withResponse.count == 1, withResponse[0].title == "Planning, revised" else {
                print("Attendee reply replaced organizer event"); exit(1)
            }
            let cancellation = calendarMessage(3, Date(timeIntervalSince1970: 300))
            let cancelled = invitation(cancellation, "UID:event-1\r\nSEQUENCE:2", method: "CANCEL")
            guard MailCalendarIndex.events(in: [oldInvite, update, cancellation], suppliedBodies: bodies.merging([cancellation.id: cancelled]) { _, new in new }).isEmpty else {
                print("Calendar cancellation handling failed"); exit(1)
            }
            // Outlook Windows TZID, VALARM isolation, DURATION, ATTENDEE PARTSTAT, and RRULE + EXDATE + RECURRENCE-ID override
            let outlookMsg = calendarMessage(10, Date(timeIntervalSince1970: 500))
            let outlookICS = invitation(outlookMsg, """
                UID:outlook-win-tz\r
                SEQUENCE:0\r
                DTSTART;TZID="India Standard Time":20261215T150000\r
                DURATION:PT45M\r
                BEGIN:VALARM\r
                ACTION:DISPLAY\r
                SUMMARY:Alarm Reminder\r
                DURATION:PT15M\r
                END:VALARM\r
                SUMMARY:Design Review\r
                ATTENDEE;PARTSTAT=ACCEPTED:mailto:me@example.com\r
                ORGANIZER;CN="Alice Boss":mailto:alice@example.com
                """)
            let outlookEvents = MailCalendarIndex.events(in: [outlookMsg], suppliedBodies: [outlookMsg.id: outlookICS])
            guard outlookEvents.count == 1,
                  outlookEvents[0].title == "Design Review",
                  outlookEvents[0].start == ISO8601DateFormatter().date(from: "2026-12-15T09:30:00Z"),
                  outlookEvents[0].end == ISO8601DateFormatter().date(from: "2026-12-15T10:15:00Z"),
                  outlookEvents[0].organizerDisplay == "Alice Boss",
                  outlookEvents[0].myStatus(ownAddresses: ["me@example.com"]) == .accepted else {
                print("Outlook TZID / VALARM / DURATION / PARTSTAT handling failed: \(outlookEvents)"); exit(1)
            }
            let recurringMsg = calendarMessage(11, Date(timeIntervalSince1970: 600))
            let recurringICS = invitation(recurringMsg, """
                UID:weekly-sync\r
                SEQUENCE:0\r
                DTSTART:20261201T100000Z\r
                DTEND:20261201T103000Z\r
                RRULE:FREQ=WEEKLY;INTERVAL=1;COUNT=4\r
                EXDATE:20261208T100000Z\r
                SUMMARY:Weekly Sync
                """)
            let overrideMsg = calendarMessage(12, Date(timeIntervalSince1970: 700))
            let overrideICS = invitation(overrideMsg, """
                UID:weekly-sync\r
                SEQUENCE:1\r
                RECURRENCE-ID:20261215T100000Z\r
                DTSTART:20261216T140000Z\r
                DTEND:20261216T143000Z\r
                SUMMARY:Weekly Sync (moved)
                """)
            let refDate = ISO8601DateFormatter().date(from: "2026-12-10T00:00:00Z")!
            let expanded = MailCalendarIndex.events(in: [recurringMsg, overrideMsg],
                                                    suppliedBodies: [recurringMsg.id: recurringICS, overrideMsg.id: overrideICS],
                                                    referenceDate: refDate)
            // 4 occurrences minus 1 EXDATE (Dec 8) minus 1 overridden (Dec 15) + 1 override (Dec 16) = 3 total
            guard expanded.count == 3,
                  expanded.contains(where: { $0.title == "Weekly Sync (moved)" && $0.start == ISO8601DateFormatter().date(from: "2026-12-16T14:00:00Z") }),
                  !expanded.contains(where: { $0.start == ISO8601DateFormatter().date(from: "2026-12-08T10:00:00Z") }),
                  !expanded.contains(where: { $0.start == ISO8601DateFormatter().date(from: "2026-12-15T10:00:00Z") }) else {
                print("Calendar RRULE / EXDATE / RECURRENCE-ID expansion failed: \(expanded.map { ($0.title, $0.start) })"); exit(1)
            }
            // EventKit all-day end date conversion (RFC 5545 exclusive DTEND -> EventKit inclusive endDate)
            let allDayStart = ISO8601DateFormatter().date(from: "2026-12-20T00:00:00Z")!
            let allDayExclusiveEnd = ISO8601DateFormatter().date(from: "2026-12-21T00:00:00Z")!
            let ekEnd = CalendarIntegration.eventKitEndDate(start: allDayStart, end: allDayExclusiveEnd, allDay: true)
            guard ekEnd < allDayExclusiveEnd && ekEnd >= allDayStart else {
                print("All-day EventKit endDate conversion failed"); exit(1)
            }
            // Trash invitations must be excluded
            let trashedInvite = MailMessage(accountID: calendarID, uid: 13, mailbox: "Trash", role: .trash,
                                            fromName: "Organizer", fromAddr: "organizer@example.com", subject: "Trash Invite",
                                            date: Date(timeIntervalSince1970: 800), isRead: false, messageID: "<13@example.com>", preview: "")
            guard MailCalendarIndex.events(in: [trashedInvite], suppliedBodies: [trashedInvite.id: invitation(trashedInvite, "UID:trash-1\r\nDTSTART:20261225T100000Z\r\nSUMMARY:Ghost")]).isEmpty else {
                print("Trashed invitation leaked into Calendar"); exit(1)
            }
            // Bank bill-pay .ics reminders (00:00-23:59, METHOD:PUBLISH, no attendees) must be classified as billReminder + allDay, not invitation
            let billMsg = MailMessage(accountID: calendarID, uid: 14, mailbox: "INBOX", role: .inbox,
                                      fromName: "HDFC Bank Bill Pay", fromAddr: "billpay@hdfcbank.net",
                                      subject: "Payment due: ICICI Credit card", date: Date(timeIntervalSince1970: 900),
                                      isRead: true, messageID: "<14@example.com>", preview: "")
            let billICS = invitation(billMsg, """
                UID:bill-1\r
                DTSTART:20260820T000000\r
                DTEND:20260820T235900\r
                SUMMARY:Payment due:7753845821 ICICI Credit card
                """, method: "PUBLISH")
            let billEvents = MailCalendarIndex.events(in: [billMsg], suppliedBodies: [billMsg.id: billICS])
            guard billEvents.count == 1, billEvents[0].kind == .billReminder, billEvents[0].allDay else {
                print("Bill-pay reminder classification or full-day normalization failed: \(billEvents)"); exit(1)
            }
            guard outlookEvents[0].kind == .invitation else {
                print("Meeting invitation kind mismatch"); exit(1)
            }
            guard MailDeliveryPreferences.validatedUndoSeconds(nil) == 10,
                  MailDeliveryPreferences.validatedUndoSeconds(-1) == 10,
                  MailDeliveryPreferences.validatedUndoSeconds(0) == 0,
                  MailDeliveryPreferences.validatedUndoSeconds(30) == 30 else {
                print("Undo Send preference validation failed"); exit(1)
            }
            var listRule = MailRule()
            listRule.mailingListContains = "engineering"
            var listMessage = oldInvite
            listMessage.listID = "Engineering updates <engineering.example.com>"
            guard listRule.matchesHeaders(listMessage), !listRule.matchesHeaders(update) else {
                print("Mailing-list rule matching failed"); exit(1)
            }
            let legacyRule = MailRule()
            let decodedRule = try JSONDecoder().decode(MailRule.self, from: JSONEncoder().encode(legacyRule))
            guard decodedRule.mailingListContains == nil, !decodedRule.matchesHeaders(update) else {
                print("Legacy or empty rule handling failed"); exit(1)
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
        } catch { print("Feature test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    /// Verifies the installed Rust library and its Swift bridge without opening a window.
    static func coreTest() {
        guard ReleaseLinks.releases?.scheme == "https", ReleaseLinks.releases?.host == "github.com",
              ReleaseLinks.releases?.path == "/sharadvc/AckMail/releases" else { print("Release link is invalid"); exit(1) }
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
        } catch { print("IDLE failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    /// Measures the real IMAP backfill calls against the isolated loopback fixture.
    static func backfillBenchmark() {
        var account = Account(preset: .custom, email: "bench@example.test", username: "bench")
        account.imapHost = "127.0.0.1"; account.imapPort = 11441; account.imapSecurity = .none
        var known: Set<UInt32> = []
        let start = CFAbsoluteTimeGetCurrent()
        var batches = 0
        do {
            while true {
                let result = try IMAPSession.backfill(account, "test", mailbox: "Custom", role: .other, known: known, expectedValidity: 7, limit: IMAPSession.historyBatchSize, includeFlags: batches == 0)
                batches += 1
                known.formUnion(result.messages.map(\.uid))
                if result.remaining == 0 { break }
            }
            guard known.count == 235 else { print("Backfill benchmark incomplete: \(known.count)"); exit(1) }
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            print(String(format: "backfill_messages=%d batches=%d elapsed_ms=%.2f messages_per_second=%.2f", known.count, batches, elapsed * 1000, Double(known.count) / elapsed))
        } catch { print("Backfill benchmark failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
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
            let largerBatch = try IMAPSession.backfill(a, "test", mailbox: "Custom", role: .other, known: [234, 235], expectedValidity: 7, limit: IMAPSession.historyBatchSize, includeFlags: true)
            guard largerBatch.messages.count == 233, largerBatch.remaining == 0,
                  largerBatch.serverUIDs.count == 235, largerBatch.unreadUIDs == Set([42, 99]) else {
                print("Larger backfill batch incomplete"); exit(1)
            }
            let reset = try IMAPSession.backfill(a, "test", mailbox: "Custom", role: .other, known: known, expectedValidity: 6)
            guard reset.uidValidity == 7, reset.messages.count == 100 else { print("UIDVALIDITY reset failed"); exit(1) }
            let criteria = try SearchQuery.criteria("from:sender after:2026-01-01")
            let found = try IMAPSession.search(a, "test", mailbox: "Custom", query: "", includeBodies: true, role: .other, criteria: criteria)
            guard Set(found.map(\.uid)) == Set([42, 99]), found.allSatisfy({ $0.role == .other }) else {
                print("Folder search failed"); exit(1)
            }
            guard found.first(where: { $0.uid == 42 })?.providerFlagged == true,
                  found.first(where: { $0.uid == 99 })?.autoSubmitted == "auto-generated" else {
                print("Provider flag or automation headers were lost"); exit(1)
            }
            let prefetched = try IMAPSession.prefetchBody(a, "test", uid: 42, mailbox: "Custom")
            let oversized = try IMAPSession.prefetchBody(a, "test", uid: 99, mailbox: "Custom")
            guard prefetched?.parsed.text?.contains("Hello") == true, oversized == nil else {
                print("Bounded message prefetch failed"); exit(1)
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
        } catch { print("Backfill failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
    }

    /// `Boop --synctest` — runs incremental sync against /tmp/boop-test/sync_mock.py (port 11440).
    /// Writes the mock's mailbox state between runs to check new-only fetches, flag updates and deletions.
    /// Exercises the normal refresh window against a synthetic old flag update.
    static func phase0bOldFlag(port: Int, count: UInt32) {
        var account = Account(preset: .custom, email: "fixture@example.test", username: "fixture")
        account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
        do {
            let result = try IMAPSession.sync(account, "fixture", mailbox: "INBOX", role: .inbox, known: count, expectedValidity: 7)
            guard result.read[1] == true, result.flagged[1] == true,
                  result.read[2] == false, result.flagged[2] == false else {
                print("FAIL: normal refresh omitted changed read or starred flags on old UIDs")
                exit(1)
            }
            if CommandLine.arguments.contains("--all-flags") {
                let expected: Set<String> = ["\\seen", "\\flagged", "\\answered", "\\deleted", "custom-keyword"]
                func allFlags(_ value: IMAPSession.SyncResult) -> [UInt32: Set<String>]? {
                    Mirror(reflecting: value).children.first { $0.label == "allFlags" }?.value as? [UInt32: Set<String>]
                }
                guard let flags = allFlags(result), flags[1] == expected, flags[2] == [] else {
                    print("FAIL: old answered/deleted/custom flags were omitted"); exit(1)
                }
                let cleared = try IMAPSession.sync(account, "fixture", mailbox: "INBOX", role: .inbox, known: count, expectedValidity: 7)
                guard let flags = allFlags(cleared), flags[1] == [], flags[2] == expected,
                      cleared.read[1] == false, cleared.flagged[1] == false,
                      cleared.read[2] == true, cleared.flagged[2] == true else {
                    print("FAIL: old flag removal or addition did not converge"); exit(1)
                }
            }
            if CommandLine.arguments.contains("--all-flags") {
                let message = MailMessage(accountID: account.id, uid: 1, mailbox: "INBOX", role: .inbox,
                    fromName: "Fixture", fromAddr: "fixture@example.test", subject: "", date: nil,
                    isRead: false, messageID: "<fixture@example.test>", preview: "")
                var legacy = MailCacheBinaryCodec.encode([account.id: ["INBOX": [1: message]]])
                legacy[4] = 1
                guard MailCacheBinaryCodec.decode(legacy)?[account.id]?["INBOX"]?[1] == message else { exit(1) }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-flag-codec-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: folder) }
                try PrivateFileStore.writeAtomically(legacy, to: folder.appendingPathComponent("cache.bin"))
                try MailCacheBinaryCodec.prepareUpgrade(in: folder)
                let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("cache-v1-backup-") }
                guard backups.count == 1, try Data(contentsOf: backups[0]) == legacy else { exit(1) }
                var flagged = message
                flagged.providerFlags = ["\\answered", "\\deleted", "custom-keyword"]
                flagged.isRead = true
                guard flagged.providerFlags?.contains("\\seen") == true else { exit(1) }
                let encoded = MailCacheBinaryCodec.encode([account.id: ["INBOX": [1: flagged]]])
                guard MailCacheBinaryCodec.decode(encoded)?[account.id]?["INBOX"]?[1] == flagged,
                      try JSONDecoder().decode(MailMessage.self, from: JSONEncoder().encode(flagged)) == flagged else { exit(1) }
                for length in 0..<encoded.count where MailCacheBinaryCodec.decode(encoded.prefix(length)) != nil { exit(1) }
            }
            print("PASS: normal refresh returned the changed old flags")
        } catch {
            print("ERROR: fixture failed: \(PrivacySafeDiagnostic.error(error))")
            exit(2)
        }
    }

    static func phase0bCapabilityTest(port: Int) {
        var account = Account(preset: .custom, email: "fixture@example.test", username: "fixture")
        account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
        do {
            let session = try IMAPSession(account, "fixture", diagnoseCapabilities: true)
            defer { session.close() }
            try session.reportAuthenticatedCapabilities()
        } catch { print("Capability fixture failed"); exit(2) }
    }

    @MainActor static func phase0bModelTest(_ args: [String]) async {
        guard args.count == 4, let slowPort = Int(args[1]), let fastPort = Int(args[2]) else { exit(2) }
        let directory = URL(fileURLWithPath: args[3], isDirectory: true).resolvingSymlinksInPath()
        let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
        guard directory.path.hasPrefix(parent), directory.lastPathComponent.hasPrefix("ackmail-model-phase0b-") else { exit(2) }
        AppModel.testingStoreDirectory = directory
        OfflineBodyStore.testingRootDirectory = directory.appendingPathComponent("offline")
        LocalSearchIndex.testingDatabaseURL = directory.appendingPathComponent("probe.sqlite")
        func account(_ port: Int, smtpPort: Int? = nil) -> Account {
            var value = Account(preset: .custom, email: "fixture@example.test", username: "fixture")
            value.imapHost = "127.0.0.1"; value.imapPort = port; value.imapSecurity = .none
            if let smtpPort { value.smtpHost = "127.0.0.1"; value.smtpPort = smtpPort; value.smtpSecurity = .none }
            return value
        }
        let slow = account(slowPort, smtpPort: args[0] == "mcp-approval" ? fastPort : nil), fast = account(fastPort)
        let model = AppModel.phase0bFixture(accounts: [slow, fast], messageCount: 100)
        switch args[0] {
        case "index-single-arrival":
            guard await model.phase0bIndexSingleArrival(slow) else { print("FAIL: one cached arrival did not reach search index"); exit(1) }
            print("One cached arrival reaches the search index")
        case "backfill-recovery":
            guard await model.phase0bBackfillRecovery(slow) else { print("FAIL: backfill retry, inbox publication or persistence"); exit(1) }
            print("Backfill retry restores and persists the complete inbox")
        case "mcp-approval":
            model.folders[slow.id, default: []].append(Folder(name: "Drafts", role: .drafts))
            let defaults = UserDefaults.standard
            let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
            var settings = original
            settings["mcpEnabled"] = true
            settings[MCPWriteAccessPolicy.key] = true
            settings["mcpAllowedAccountIDs"] = [slow.id.uuidString]
            settings["ackmail.signature"] = "Fixture Signature"
            defaults.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
            let id = "\(slow.id.uuidString)-INBOX-1"
            let readArgs: [String: Any] = ["id": id, "read": true, "confirm": true]
            var readOnly = settings
            readOnly[MCPWriteAccessPolicy.key] = false
            defaults.setVolatileDomain(readOnly, forName: UserDefaults.argumentDomain)
            let readOnlyServer = MCPServer(model: model, presentApproval: { _ in true }, passwordForAccount: { _ in "fixture" })
            do { _ = try await readOnlyServer.callTool("draft_reply", ["id": id, "body": "Reviewed fixture draft"]); print("FAIL: read-only MCP saved a draft"); exit(1) }
            catch { guard error.localizedDescription.contains("disabled") else { print("ERROR: read-only draft failed unexpectedly"); exit(2) } }
            defaults.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
            var deniedActions: [MCPActionDescription] = []
            let deny = MCPServer(model: model, presentApproval: { action in deniedActions.append(action); return false }, passwordForAccount: { _ in "fixture" })
            do { _ = try await deny.callTool("mark_read", readArgs); print("FAIL: denied MCP write ran"); exit(1) }
            catch { guard error.localizedDescription.contains("not approved") else { print("ERROR: denial did not reach approval"); exit(2) } }
            do { _ = try await deny.callTool("send_reply", ["id": id, "body": "Reviewed fixture reply", "confirm": true]); print("FAIL: denied MCP reply ran"); exit(1) }
            catch { guard error.localizedDescription.contains("not approved") else { print("ERROR: reply denial did not reach approval"); exit(2) } }
            guard let reply = deniedActions.last, reply.kind == "send_reply", reply.accountID == slow.id.uuidString,
                  reply.messageID == id, reply.detail.contains("To: fixture@example.test"),
                      reply.detail.contains("Reviewed fixture reply\n\nFixture Signature") else {
                print("FAIL: reply approval omitted its account, recipient, message, or body"); exit(1)
            }
            do { _ = try await deny.callTool("draft_reply", ["id": id, "body": "Reviewed fixture draft"]); print("FAIL: denied MCP draft ran"); exit(1) }
            catch { guard error.localizedDescription.contains("not approved") else { print("ERROR: draft denial did not reach approval"); exit(2) } }
            guard deniedActions.last?.kind == "draft_reply", deniedActions.last?.detail.contains("Reviewed fixture draft") == true else {
                print("FAIL: draft approval omitted its text"); exit(1)
            }
            let revoke = MCPServer(model: model, presentApproval: { _ in
                var revoked = settings
                revoked[MCPWriteAccessPolicy.key] = false
                defaults.setVolatileDomain(revoked, forName: UserDefaults.argumentDomain)
                return true
            }, passwordForAccount: { _ in "fixture" })
            do { _ = try await revoke.callTool("mark_read", readArgs); print("FAIL: revoked MCP write ran"); exit(1) }
            catch { guard error.localizedDescription.contains("not approved") else { print("ERROR: revoked approval failed unexpectedly"); exit(2) } }
            defaults.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
            var seen: MCPActionDescription?
            let approve = MCPServer(model: model, presentApproval: { action in seen = action; return true }, passwordForAccount: { _ in "fixture" })
            do {
                _ = try await approve.callTool("mark_read", readArgs)
                guard seen?.kind == "mark_read", seen?.accountID == slow.id.uuidString,
                      seen?.messageID == id, seen?.detail.contains("Set status: read") == true else {
                    print("FAIL: native approval did not contain the exact target and action"); exit(1)
                }
                _ = try await approve.callTool("send_reply", ["id": id, "body": "Reviewed fixture reply", "confirm": true])
                guard seen?.kind == "send_reply", seen?.detail.contains("To: fixture@example.test") == true,
                      seen?.detail.contains("Reviewed fixture reply\n\nFixture Signature") == true else {
                    print("FAIL: sent reply did not match the reviewed target and text"); exit(1)
                }
                _ = try await approve.callTool("draft_reply", ["id": id, "body": "Reviewed fixture draft"])
                guard seen?.kind == "draft_reply", seen?.detail.contains("To: fixture@example.test") == true,
                      seen?.detail.contains("Reviewed fixture draft") == true else {
                    print("FAIL: saved draft did not match the reviewed target and text"); exit(1)
                }
            } catch { print("ERROR: approved MCP write failed: \(PrivacySafeDiagnostic.error(error))"); exit(2) }
        case "prepared-reply":
            guard var message = model.sourceMessage("\(slow.id.uuidString)-INBOX-1") else { exit(2) }
            do {
                let prepared = try model.prepareQuickReply(message, text: "Reviewed fixture reply")
                let encoded = Data(prepared.text.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
                let raw = String(decoding: prepared.raw, as: UTF8.self)
                guard prepared.recipient == "fixture@example.test", raw.contains(encoded),
                      raw.contains("To: \(prepared.recipient)"), raw.contains("Subject: ") else {
                    print("FAIL: prepared reply does not match reviewed details"); exit(1)
                }
                message.subject = "Changed after preparation"
                let changed = try model.prepareQuickReply(message, text: "Different reply")
                guard prepared.subject != changed.subject, prepared.text != changed.text,
                      prepared.raw != changed.raw, String(decoding: prepared.raw, as: UTF8.self).contains(encoded) else {
                    print("FAIL: prepared reply was not frozen"); exit(1)
                }
            } catch { print("FAIL: prepared reply fixture failed"); exit(1) }
        case "final-batch-category":
            for _ in 0..<500 where !model.labelSnapshotReady { try? await Task.sleep(for: .milliseconds(10)) }
            guard model.labelSnapshotReady else { exit(2) }
            model.phase0bPublishFinalBatch(slow.id)
            for _ in 0..<200 where !model.inboxMessages(for: .primary).contains(where: { $0.uid == 9999 && $0.accountID == slow.id }) {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.inboxMessages(for: .primary).contains(where: { $0.uid == 9999 && $0.accountID == slow.id }) else {
                print("FAIL: final batch absent from category"); exit(1)
            }
        case let scenario where scenario.hasPrefix("notch-preview-"):
            let mode = String(scenario.dropFirst("notch-preview-".count))
            guard let message = model.sourceMessage("\(slow.id.uuidString)-INBOX-1") else { exit(1) }
            model.detail = .settings
            if mode == "cached" {
                let raw = Data("Message-ID: <1@example.test>\r\nContent-Type: text/plain\r\n\r\nFull original body\r\nSecond paragraph".utf8)
                do { try OfflineBodyStore.write(raw, for: message.id, accountID: slow.id) }
                catch { print("Preview fixture write failed"); exit(1) }
            }
            let loading = Task { try await model.notificationPreview(for: message) }
            if mode == "reset" || mode == "cancel" {
                let started = directory.appendingPathComponent("fetch-started")
                for _ in 0..<1000 where !FileManager.default.fileExists(atPath: started.path) {
                    try? await Task.sleep(for: .milliseconds(5))
                }
                guard FileManager.default.fileExists(atPath: started.path) else { print("Preview fetch never started"); exit(1) }
                do {
                    if mode == "reset" { try await model.phase0bResetFixtureMailbox(accountID: slow.id, mailbox: "INBOX") }
                    else { loading.cancel() }
                    try Data().write(to: directory.appendingPathComponent("release-fetch"))
                } catch { print("Preview invalidation fixture failed"); exit(1) }
            }
            let expectSuccess = ["plain", "html", "cached"].contains(mode)
            do {
                let content = try await loading.value
                guard expectSuccess, content.text.contains("Full original body"), content.text.contains("Second paragraph"),
                      !content.text.contains("<img"), !content.truncated else { print("Preview content or guard failed"); exit(1) }
            } catch {
                guard !expectSuccess else { print("Preview unexpectedly refused: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            guard model.detail == .settings, model.body == nil,
                  model.sourceMessage(message.id)?.isRead != true else { print("Preview changed reader or read status"); exit(1) }
            let bounded = MailPreviewContent(MIME.Parsed(text: String(repeating: "x", count: MailPreviewContent.displayLimit + 1), html: nil))
            guard bounded.truncated, bounded.text.count == MailPreviewContent.displayLimit else { print("Preview text bound failed"); exit(1) }
            let inert = MailPreviewContent(MIME.Parsed(text: nil, html: "<script>never execute</script><p>Visible</p><img src='https://invalid.test/tracker'>"))
            guard inert.text == "Visible" else { print("Preview HTML did not become inert text"); exit(1) }
            print("Notch preview model isolation and guards OK")
        case "all-flags":
            let id = "\(slow.id.uuidString)-INBOX-1"
            await model.refresh(accountID: slow.id)
            guard model.sourceMessage(id)?.providerFlags == ["\\seen", "\\flagged", "\\answered", "\\deleted", "custom-keyword"] else {
                print("Full flags did not reach the model"); exit(1)
            }
            let newID = "\(slow.id.uuidString)-INBOX-101"
            guard model.sourceMessage(newID)?.providerFlags?.contains("\\answered") == true,
                  model.sourceMessage(newID)?.isRead == true else { print("New header flags were not parsed"); exit(1) }
            for _ in 0..<200 where model.message(id)?.providerFlags == nil { try? await Task.sleep(for: .milliseconds(10)) }
            guard model.message(id)?.providerFlags?.contains("\\answered") == true else { exit(1) }
            await model.refresh(accountID: slow.id)
            guard model.sourceMessage(id)?.providerFlags == [], model.sourceMessage(id)?.isRead == false,
                  model.sourceMessage(newID)?.providerFlags == [], model.sourceMessage(newID)?.isRead == false else {
                print("Flag removal did not reach the model"); exit(1)
            }
            let file = directory.appendingPathComponent("cache.bin")
            for _ in 0..<500 where !FileManager.default.fileExists(atPath: file.path) { try? await Task.sleep(for: .milliseconds(10)) }
            guard let data = try? Data(contentsOf: file),
                  MailCacheBinaryCodec.decode(data)?[slow.id]?["INBOX"]?[1]?.providerFlags == [] else {
                print("Full flags did not survive persistence"); exit(1)
            }
        case "tofu":
            model.phase0bForgetValidity(slow.id)
            guard model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == nil else { exit(1) }
            await model.refresh(accountID: slow.id)
            guard model.phase0bCachedCount(slow.id) == 40 else { print("Unverified cache survived resync"); exit(1) }
            for _ in 0..<500 where model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == nil {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == 7,
                  let data = try? Data(contentsOf: directory.appendingPathComponent("uid-validity.json")),
                  let saved = try? JSONDecoder().decode([UUID: [String: UInt64]].self, from: data),
                  saved[slow.id]?["INBOX"] == 7 else { print("First-use generation not committed"); exit(1) }
        case "during-reset":
            guard let message = model.message("\(slow.id.uuidString)-INBOX-1"), model.phase0bSuspendBodyWrites(true) else { exit(2) }
            let reset = Task { try await model.phase0bResetFixtureMailbox(accountID: slow.id, mailbox: "INBOX") }
            for _ in 0..<500 where model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") != nil {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == nil else { exit(2) }
            await model.performBulk([message], action: .read)
            let refused = model.actionError != nil
            model.phase0bSuspendBodyWrites(false)
            do { try await reset.value } catch { print("Reset fixture failed"); exit(2) }
            guard refused else { print("Bulk action accepted unverified UIDs during reset"); exit(1) }
        case "expired-undo":
            guard model.phase0bArmUndoFixture(slow.id) else { exit(2) }
            for _ in 0..<2400 where model.archiveUndoMessages != nil {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.archiveUndoMessages == nil, model.archiveUndoStatus?.lowercased().contains("expired") == true else {
                print("Expired undo was silently discarded"); exit(1)
            }
            await model.undoArchive()
            guard model.actionError != nil else { print("Refused undo had no visible error"); exit(1) }
        case "removed-account-epoch":
            let ticket = model.mailboxActionTicket(accountID: slow.id, mailbox: "INBOX")
            model.removeAccount(slow)
            guard !ticket.isCurrent else { print("Queued action survived account removal"); exit(1) }
        case "remove-account-with-queue":
            let ticket = model.mailboxActionTicket(accountID: slow.id, mailbox: "INBOX")
            var queued = ScheduledMail(accountID: slow.id, to: "fixture@example.test", cc: "", subject: "fixture", body: "fixture", inReplyTo: nil, sendAt: Date().addingTimeInterval(3600))
            model.scheduled = [queued]
            model.removeAccount(slow)
            guard model.accounts.contains(where: { $0.id == slow.id }), model.scheduled == [queued], ticket.isCurrent,
                  model.actionError?.contains("Check Sent") == true else { print("Account removal orphaned queued mail"); exit(1) }
            queued.lastTried = Date()
            model.scheduled = [queued]
            model.removeAccount(slow)
            guard model.accounts.contains(where: { $0.id == slow.id }), model.scheduled == [queued], ticket.isCurrent else {
                print("Account removal orphaned an uncertain send"); exit(1)
            }
        case "remove-account-write-failure":
            let ticket = model.mailboxActionTicket(accountID: slow.id, mailbox: "INBOX")
            setenv("BOOP_FAULT", "fail-directory-fsync", 1)
            model.removeAccount(slow)
            unsetenv("BOOP_FAULT")
            guard model.accounts.contains(where: { $0.id == slow.id }), ticket.isCurrent,
                  model.actionError != nil, model.accountStoreError != nil else { print("Failed account removal discarded active state"); exit(1) }
            model.removeAccount(slow)
            guard model.accounts.contains(where: { $0.id == slow.id }), ticket.isCurrent else {
                print("Uncertain account state allowed another removal"); exit(1)
            }
        case "directory-sync-failure":
            model.phase0bForgetValidity(slow.id)
            setenv("BOOP_FAULT", "fail-directory-fsync", 1)
            defer { unsetenv("BOOP_FAULT") }
            await model.refresh(accountID: slow.id)
            let pending = directory.appendingPathComponent("sync-snapshot.pending")
            for _ in 0..<500 where !FileManager.default.fileExists(atPath: pending.path) || model.actionError == nil {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard FileManager.default.fileExists(atPath: pending.path) else { print("Directory sync fault boundary was not reached"); exit(1) }
            guard model.actionError != nil, model.storageWarning != nil else { print("Directory sync failure was not surfaced"); exit(1) }
            guard model.newestUID(slow.id, .inbox) == nil,
                  model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == nil else {
                print("Directory sync failure advanced an uncommitted generation"); exit(1)
            }
            unsetenv("BOOP_FAULT")
            await model.refresh(accountID: slow.id)
            for _ in 0..<500 where model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == nil {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.mailboxValidity(accountID: slow.id, mailbox: "INBOX") == 7,
                  model.newestUID(slow.id, .inbox) == 101 else { print("Directory sync failure did not recover"); exit(1) }
        case "watermark":
            let cacheFile = directory.appendingPathComponent("cache.bin")
            do { try FileManager.default.createDirectory(at: cacheFile, withIntermediateDirectories: false) }
            catch { print("ERROR: could not create write obstruction"); exit(2) }
            await model.refresh(accountID: slow.id)
            guard model.errors[slow.id] == nil, model.phase0bCachedCount(slow.id) == 101 else {
                print("ERROR: refresh did not fetch fixture UID 101"); exit(2)
            }
            for _ in 0..<500 where model.actionError == nil {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.actionError != nil, model.newestUID(slow.id, .inbox) == 100 else {
                print("FAIL: cache write failure did not retain the committed watermark"); exit(1)
            }
            do { try FileManager.default.removeItem(at: cacheFile) }
            catch { print("ERROR: could not remove write obstruction"); exit(2) }
            // A fresh model must replay the interrupted save before using its watermark.
            let restored = AppModel(managesBackgroundMail: false)
            for _ in 0..<500 where restored.cacheLoading {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard !restored.cacheLoading, restored.newestUID(slow.id, .inbox) == 101,
                  restored.phase0bCachedCount(slow.id) == 101 else {
                print("FAIL: app restart did not recover cache and watermark together"); exit(1)
            }
        case "missing-fetch", "missing-count":
            await model.refresh(accountID: slow.id)
            guard model.errors[slow.id] != nil, model.newestUID(slow.id, .inbox) == 100,
                  model.phase0bCachedCount(slow.id) == 100 else {
                print("FAIL: incomplete IMAP response was treated as a successful refresh"); exit(1)
            }
        case "reset", "reset-reused":
            let results = await model.phase0bResetProbe(slow, reusesUID: args[0] == "reset-reused")
            let data = try! JSONSerialization.data(withJSONObject: results, options: [.sortedKeys])
            print("RESET_PROBE " + String(decoding: data, as: UTF8.self))
            return
        case "idle-retry":
            var attempts = 0
            model.phase0bOnIdleAttempt = { id in if id == slow.id { attempts += 1 } }
            model.phase0bStartIdle(slow)
            for _ in 0..<2200 where attempts < 3 { try? await Task.sleep(for: .milliseconds(10)) }
            guard attempts >= 3 else { print("IDLE retry did not recover"); exit(1) }
            for _ in 0..<500 where model.liveStatus[slow.id]?.hasPrefix("Reconnecting") != true && model.liveStatus[slow.id] != "Polling" {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard model.liveStatus[slow.id]?.hasPrefix("Reconnecting") == true || model.liveStatus[slow.id] == "Polling" else { exit(1) }
            return
        case "idle-poll":
            model.phase0bStartIdle(slow)
            for _ in 0..<500 where model.liveStatus[slow.id] != "Live updates" { try? await Task.sleep(for: .milliseconds(10)) }
            guard model.liveStatus[slow.id] == "Live updates" else { print("IDLE did not become ready"); exit(1) }
            model.phase0bTick(.distantFuture)
            for _ in 0..<500 where model.lastAccountSync[fast.id] == nil || model.loading { try? await Task.sleep(for: .milliseconds(10)) }
            guard model.lastAccountSync[fast.id] != nil else { print("Fallback account was not polled"); exit(1) }
            try? await Task.sleep(for: .milliseconds(100))
            return
        case "poll-fast":
            model.phase0bTick(.distantFuture)
            for _ in 0..<500 where model.lastAccountSync[fast.id] == nil { try? await Task.sleep(for: .milliseconds(2)) }
            guard model.lastAccountSync[fast.id] != nil, model.lastAccountSync[slow.id] == nil else {
                print("Timer polling blocked a fast account behind a slow account"); exit(1)
            }
            for _ in 0..<1000 where model.loading { try? await Task.sleep(for: .milliseconds(2)) }
            guard model.lastAccountSync[slow.id] != nil else { exit(1) }
        case "network-flaps":
            model.setNetworkAvailability(false)
            guard model.connectionNeedsAttention, model.connectionSummary.hasPrefix("Offline") else { exit(1) }
            model.phase0bTick(.distantFuture)
            try? await Task.sleep(for: .milliseconds(100))
            guard model.lastAccountSync.isEmpty, !model.loading else { print("Offline state started polling"); exit(1) }
            model.setNetworkAvailability(true)
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<10 { group.addTask { @MainActor in await model.catchUpAfterInterruption() } }
            }
            try? await Task.sleep(for: .milliseconds(100))
            guard model.errors.isEmpty else { exit(1) }
        case "silent":
            var readies = 0
            model.phase0bOnIdleReady = { id in if id == slow.id { readies += 1 } }
            model.phase0bStartIdle(slow)
            for _ in 0..<11_000 where readies < 2 { try? await Task.sleep(for: .milliseconds(10)) }
            guard readies >= 2 else { print("Silent IDLE never recovered"); exit(1) }
            print("IDLE_STATUS " + (model.liveStatus[slow.id] ?? "missing"))
            return
        case "empty":
            await model.refresh(accountID: slow.id)
            guard model.errors[slow.id] == nil else { print("ERROR: fixture network failed"); exit(2) }
            guard model.phase0bCachedCount(slow.id) == 0 else { print("FAIL: empty server mailbox left cached ghost messages"); exit(1) }
            guard model.phase0bCachedCount(fast.id) == 100 else { print("FAIL: unrelated account changed"); exit(1) }
        case "old-expunge":
            await model.refresh(accountID: slow.id)
            guard model.errors[slow.id] == nil else { print("ERROR: expunge fixture network failed"); exit(2) }
            guard !model.phase0bHasUID(1, accountID: slow.id),
                  model.phase0bHasUID(100, accountID: slow.id), model.phase0bCachedCount(slow.id) == 99,
                  model.phase0bCachedCount(fast.id) == 100 else {
                print("FAIL: old expunge did not reconcile the affected inbox only"); exit(1)
            }
        case "fast":
            let task = Task { await model.refresh(accountID: slow.id) }
            for _ in 0..<200 where !model.loading {
                try? await Task.sleep(for: .milliseconds(1))
            }
            guard model.loading, model.lastAccountSync[slow.id] == nil else {
                print("ERROR: slow refresh was not active at the test boundary"); exit(2)
            }
            await model.refresh(accountID: fast.id)
            let fastFinished = model.lastAccountSync[fast.id] != nil
            await task.value
            guard fastFinished else { print("FAIL: fast account refresh was deferred behind slow account"); exit(1) }
        case "fast-during-all":
            let all = Task { await model.refresh() }
            for _ in 0..<2_500 where model.lastAccountSync[fast.id] == nil || model.phase0bIsRefreshing(fast.id) {
                try? await Task.sleep(for: .milliseconds(2))
            }
            guard let first = model.lastAccountSync[fast.id], !model.phase0bIsRefreshing(fast.id),
                  model.lastAccountSync[slow.id] == nil else {
                print("ERROR: first fast refresh did not finish during slow refresh"); exit(2)
            }
            await model.refresh(accountID: fast.id)
            guard model.lastAccountSync[fast.id] != first, model.lastAccountSync[slow.id] == nil else {
                print("FAIL: fast account could not refresh again during slow refresh"); exit(1)
            }
            do { try Data().write(to: directory.appendingPathComponent("release-slow")) }
            catch { print("ERROR: could not release slow server"); exit(2) }
            await all.value
            guard model.lastAccountSync[slow.id] != nil else { print("ERROR: slow refresh failed"); exit(2) }
        case "overlap", "wake":
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<10 {
                    group.addTask { @MainActor in
                        if args[0] == "wake" { await model.catchUpAfterInterruption() }
                        else { await model.refresh(accountID: slow.id) }
                    }
                }
            }
            // Let the coalesced refresh scheduled by the model complete.
            try? await Task.sleep(for: .seconds(2))
            guard model.errors.isEmpty else { print("ERROR: fixture network failed"); exit(2) }
        default: exit(2)
        }
        print("PASS: model scenario \(args[0])")
    }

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
            } catch { print(label, PrivacySafeDiagnostic.error(error)) }
        }
        write([(11, false), (12, true), (13, false)])
        run("full      ", nil)
        run("nothing   ", 13)
        write([(11, true), (13, false), (14, false)])     // 11 marked read, 12 deleted, 14 arrived
        run("delta     ", 13)
    }

    static func run() {
        let args = CommandLine.arguments
        let receiptFixture = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-move-fixture-\(UUID().uuidString)")
        if !args.contains("--partial-copy-test") { MoveCopyReceiptStore.testingDirectory = receiptFixture }
        defer {
            if !args.contains("--partial-copy-test") { try? FileManager.default.removeItem(at: receiptFixture) }
        }
        if let index = args.firstIndex(of: "--partial-copy-test"), args.count > index + 3,
           let port = Int(args[index + 1]), (1024...65535).contains(port) {
            let directory = URL(fileURLWithPath: args[index + 2]).resolvingSymlinksInPath()
            let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
            let uids = args[index + 3].split(separator: ",").compactMap { UInt32($0) }
            guard directory.path.hasPrefix(temporary), directory.lastPathComponent.hasPrefix("ackmail-partial-copy-"),
                  !uids.isEmpty, Set(uids).isSubset(of: [1, 3]),
                  let fixtureID = UUID(uuidString: "00000000-0000-4000-8000-000000000001") else { exit(2) }
            MoveCopyReceiptStore.testingDirectory = directory
            var account = Account(preset: .custom, email: "fixture@example.test", username: "fixture")
            account.id = fixtureID
            account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
            let ticket = MailboxActionEpochs().ticket(accountID: account.id, mailbox: "INBOX")
            do {
                if uids.count == 1 {
                    _ = try IMAPSession.move(account, "fixture", uid: uids[0], from: "INBOX", to: "Archive",
                        expectedValidity: 7, messageID: "<fixture-\(uids[0])@example.test>", actionTicket: ticket)
                } else {
                    let result = try IMAPSession.moveMany(account, "fixture", uids: uids, from: "INBOX", to: "Archive",
                        expectedValidity: 7, messageIDs: Dictionary(uniqueKeysWithValues: uids.map { ($0, "<fixture-\($0)@example.test>") }), actionTicket: ticket)
                    guard result.failed.isEmpty, Set(result.moved) == Set(uids) else { throw MailError("Transfer fixture did not finish") }
                }
                print("{\"outcome\":\"succeeded\"}")
            } catch { print("{\"outcome\":\"refused\"}") }
            return
        }
        if args.contains("--storage-integrity-test") {
            do {
                try LocalSearchIndex.storageFailureTest()
                let root = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-body-failure-\(UUID().uuidString)")
                try Data("not a directory".utf8).write(to: root)
                defer { OfflineBodyStore.testingRootDirectory = nil; try? FileManager.default.removeItem(at: root) }
                OfflineBodyStore.testingRootDirectory = root
                let account = UUID()
                do {
                    try OfflineBodyStore.write(Data("fixture body".utf8), for: "fixture", accountID: account)
                    throw MailError("Offline body failure was ignored")
                } catch let failure as StorageFailure {
                    guard failure.area == .offlineBody else { throw failure }
                }
                guard !OfflineBodyStore.contains("fixture", accountID: account), OfflineBodyStore.lastFailure != nil else {
                    throw MailError("Failed disk write was falsely reported as cached")
                }
                print("Offline body failure is typed and never reported as cached")
            } catch { print(PrivacySafeDiagnostic.error(error)); exit(1) }
            return
        }
        if let index = args.firstIndex(of: "--tls-probe"), args.count > index + 1,
           let port = Int(args[index + 1]), (1024...65535).contains(port) {
            do {
                let connection = try Conn(host: "localhost", port: port, implicitTLS: true, insecure: false, deadline: 3)
                defer { connection.close() }
                _ = try connection.readLine()
                print("Invalid TLS certificate accepted"); exit(1)
            } catch { print("Default TLS rejected fixture certificate"); return }
        }
        if args.contains("--tls-consent-test") {
            do {
                for preset in Preset.allCases {
                    var account = Account(preset: preset, email: "fixture@example.test", username: "fixture")
                    guard !account.insecureTLS else { throw MailError("Insecure default") }
                    account.insecureTLS = true
                    do { try account.validateTLSConsent(); exit(1) } catch {}
                    account.insecureTLSConsent = account.tlsConsentScope
                    try account.validateTLSConsent()
                    account.imapHost += ".changed"
                    do { try account.validateTLSConsent(); exit(1) } catch {}
                }
                print("Per-account TLS consent is explicit and bound to server configuration")
            } catch { print("TLS consent regression failed"); exit(1) }
            return
        }
        if args.contains("--transport-security-test") {
            var account = Account(preset: .custom, email: "fixture@example.test", username: "fixture")
            account.imapHost = "remote.invalid"; account.imapSecurity = .none
            account.smtpHost = "remote.invalid"; account.smtpSecurity = .none
            do { _ = try IMAPSession(account, "fixture"); print("Remote plaintext IMAP accepted"); exit(1) }
            catch { guard error.localizedDescription.contains("Unencrypted IMAP") else { print("IMAP reached the network before the guard"); exit(1) } }
            do { try SMTP.send(account, "fixture", from: "fixture@example.test", to: ["other@example.test"], raw: Data()); print("Remote plaintext SMTP accepted"); exit(1) }
            catch { guard error.localizedDescription.contains("Unencrypted SMTP") else { print("SMTP reached the network before the guard"); exit(1) } }
            print("Remote plaintext IMAP and SMTP rejected before network access")
            return
        }
        if let index = args.firstIndex(of: "--dovecot-fixture"), args.count > index + 1 {
            Task { @MainActor in
                do { try await dovecotTest(configPath: args[index + 1]); exit(0) }
                catch { print("Dovecot fixture failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if args.contains("--capabilities") {
            let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop/accounts.json")
            do {
                let accounts = try JSONDecoder().decode([Account].self, from: Data(contentsOf: url))
                for (index, account) in accounts.enumerated() {
                    print("Account \(index + 1) (\(account.preset.rawValue))")
                    do {
                        let password: String
                        if account.oauth != nil { password = "" }
                        else {
                            guard let saved = try Keychain.read(account.id.uuidString) else {
                                print("unverified: saved credential unavailable"); continue
                            }
                            password = saved
                        }
                        let session = try IMAPSession(account, password, diagnoseCapabilities: true)
                        defer { session.close() }
                        try session.reportAuthenticatedCapabilities()
                    } catch { print("unverified: connection or authentication failed") }
                }
            } catch { print("unverified: account inventory unavailable"); exit(1) }
            return
        }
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
                print("IMAP search failed: \(PrivacySafeDiagnostic.error(error))")
                exit(1)
            }
            return
        }
        if let index = args.firstIndex(of: "--movetest"), args.count > index + 1, let port = Int(args[index + 1]) {
            var account = Account(preset: .custom, email: "test@example.test", username: "test")
            account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
            let fixtureEpochs = MailboxActionEpochs()
            let fixtureAccountID = account.id
            func fixtureTicket(_ mailbox: String = "INBOX") -> MailboxActionTicket {
                fixtureEpochs.ticket(accountID: fixtureAccountID, mailbox: mailbox)
            }
            if args.contains("--mutation-guard-matrix") {
                let epochs = MailboxActionEpochs()
                let wrongFolder = epochs.ticket(accountID: account.id, mailbox: "Archive")
                let wrongAccount = epochs.ticket(accountID: UUID(), mailbox: "INBOX")
                let message = MailMessage(accountID: account.id, uid: 1, mailbox: "INBOX", role: .inbox,
                    fromName: "Fixture", fromAddr: "fixture@example.test", subject: "", date: nil,
                    isRead: false, messageID: "<fixture@example.test>", preview: "")
                let operations: [() throws -> Void] = [
                    { _ = try IMAPSession.bodyWithRaw(account, "test", uid: 1, mailbox: "INBOX", markRead: true) },
                    { _ = try IMAPSession.bodyWithRaw(account, "test", uid: 1, mailbox: "INBOX", markRead: true,
                        actionTicket: epochs.ticket(accountID: account.id, mailbox: "INBOX")) },
                    { _ = try IMAPSession.body(account, "test", uid: 1, mailbox: "INBOX", markRead: true,
                        expectedValidity: 8, actionTicket: epochs.ticket(accountID: account.id, mailbox: "INBOX")) },
                    { try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true, expectedValidity: 7) },
                    { try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true, expectedValidity: 7, actionTicket: wrongFolder) },
                    { try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true, expectedValidity: 7, actionTicket: wrongAccount) },
                    { _ = try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: 7) },
                    { _ = try IMAPSession.moveMany(account, "test", uids: [1, 2], from: "INBOX", to: "Archive", expectedValidity: 7) },
                    { try IMAPSession.undoMove(ArchiveUndoRecord(message: message, destination: .init(mailbox: "Archive", validity: 9, uid: 42)), account: account, password: "test") },
                ]
                var accepted = 0
                for operation in operations {
                    do { try operation(); accepted += 1 }
                    catch {
                        guard ["no verified generation", "no active mailbox epoch", "does not belong", "action expired", "mailbox identity could not be confirmed"].contains(where: error.localizedDescription.contains) else {
                            print("Unexpected guard fixture failure"); exit(1)
                        }
                    }
                }
                guard accepted == 0 else { print("Unguarded mutation paths accepted: \(accepted)"); exit(1) }
                do {
                    let current = epochs.ticket(accountID: account.id, mailbox: "INBOX")
                    _ = try IMAPSession.bodyWithRaw(account, "test", uid: 100, mailbox: "INBOX", markRead: true,
                        expectedValidity: 7, actionTicket: current)
                    try IMAPSession.setRead(account, "test", uid: 101, mailbox: "INBOX", read: false,
                        expectedValidity: 7, actionTicket: current)
                    let captured = epochs.snapshot()
                    epochs.invalidateAccount(account.id)
                    let delayed = epochs.ticket(accountID: account.id, mailbox: "INBOX", snapshot: captured)
                    guard !delayed.isCurrent, !current.isCurrent, wrongAccount.isCurrent else {
                        print("Account epoch snapshot did not isolate removed account"); exit(1)
                    }
                } catch { print("Guarded positive control failed"); exit(1) }
                print("All missing or mismatched mutation guards refused; valid controls and account snapshots passed")
                return
            }
            if args.contains("--epochidentitytest") {
                let epochs = MailboxActionEpochs()
                let ticket = epochs.ticket(accountID: account.id, mailbox: "INBOX")
                let unaffected = epochs.ticket(accountID: account.id, mailbox: "Archive")
                let queue = DispatchQueue(label: "ackmail.fixture.queued-actions")
                let work = DispatchGroup()
                queue.suspend()
                let actions: [() throws -> Void] = [
                    { try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true,
                        expectedValidity: 7, actionTicket: ticket) },
                    { _ = try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive",
                        expectedValidity: 7, actionTicket: ticket) },
                    { _ = try IMAPSession.moveMany(account, "test", uids: [1], from: "INBOX", to: "Archive",
                        expectedValidity: 7, actionTicket: ticket) },
                ]
                for action in actions {
                    work.enter()
                    queue.async {
                        defer { work.leave() }
                        do {
                            try action()
                            print("Queued action survived local reset"); exit(1)
                        } catch {
                            guard error.localizedDescription.contains("action expired") else { exit(1) }
                        }
                    }
                }
                epochs.invalidate(accountID: account.id, mailbox: "INBOX")
                queue.resume()
                guard work.wait(timeout: .now() + 10) == .success, unaffected.isCurrent else { exit(1) }
                do {
                    try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true,
                        expectedValidity: 7, actionTicket: epochs.ticket(accountID: account.id, mailbox: "INBOX"))
                } catch { print("Fresh action failed"); exit(1) }
                return
            }
            if args.contains("--undoidentitytest") {
                var message = MailMessage(accountID: account.id, uid: 1, mailbox: "INBOX", role: .inbox,
                    fromName: "Fixture", fromAddr: "fixture@example.test", subject: "", date: nil,
                    isRead: false, messageID: "<original@example.test>", preview: "")
                if args.contains("--copyuid-no-message-id") { message.messageID = "" }
                do {
                    let destination = try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive",
                        expectedValidity: 7, messageID: message.messageID, actionTicket: fixtureTicket())
                    guard let destination, destination == MailboxUIDIdentity(mailbox: "Archive", validity: 9, uid: 42) else {
                        print("Missing or incorrect undo receipt"); exit(1)
                    }
                    let record = ArchiveUndoRecord(message: message, destination: destination, actionTicket: fixtureTicket("Archive"))
                    do {
                        try IMAPSession.undoMove(record, account: account, password: "test")
                        guard !args.contains("--undo-reset") else { print("Undo mutated a reset mailbox"); exit(1) }
                    } catch {
                        guard args.contains("--undo-reset") else { throw error }
                    }
                } catch { print("Undo identity test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
                return
            }
            if args.contains("--movevaliditytest") {
                let expected: UInt64? = args.contains("--unknown-generation") ? nil : 7
                let operations: [() throws -> Void] = [
                    { try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: expected, actionTicket: fixtureTicket()) },
                    { _ = try IMAPSession.moveMany(account, "test", uids: [2, 3], from: "INBOX", to: "Archive", expectedValidity: expected, actionTicket: fixtureTicket()) },
                    { try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true, expectedValidity: expected, actionTicket: fixtureTicket()) },
                ]
                for operation in operations {
                    do {
                        try operation()
                        print("A mutation proceeded with an unconfirmed UIDVALIDITY.")
                        exit(1)
                    } catch {
                        guard error.localizedDescription.contains("mailbox identity could not be confirmed") || error.localizedDescription.contains("no verified generation") else {
                            print("Unexpected mutation error: \(PrivacySafeDiagnostic.error(error))")
                            exit(1)
                        }
                    }
                }
                return
            }
            if args.contains("--movemissing") {
                do {
                    try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: 7, actionTicket: fixtureTicket())
                    fatalError("Missing message was reported as moved")
                } catch {
                    guard error.localizedDescription.contains("no longer") else { fatalError("Unexpected failure: \(error)") }
                    print("Missing message rejected")
                    return
                }
            }
            do {
                try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: 7, actionTicket: fixtureTicket())
                let result = try IMAPSession.moveMany(account, "test", uids: [2, 3], from: "INBOX", to: "Archive", expectedValidity: 7, actionTicket: fixtureTicket())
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
                print("Diagnostic message count: \(snap.messages.count)")
            } catch { print(PrivacySafeDiagnostic.error(error)) }
            return
        }
        if args.contains("--oauth-deadline-test") {
            let sem = DispatchSemaphore(value: 0)
            Task {
                do {
                    let stalled = try Loopback()
                    let started = Date()
                    do {
                        _ = try await stalled.start(startupTimeout: 0.1, startListener: { _ in })
                        exit(1)
                    } catch {
                        guard Date().timeIntervalSince(started) < 1 else { exit(1) }
                    }
                    let callback = try Loopback(callbackTimeout: 0.15)
                    defer { callback.stop() }
                    let port = try await callback.start()
                    let connection = try Conn(host: "127.0.0.1", port: Int(port), implicitTLS: false, insecure: false, deadline: 3)
                    defer { connection.close() }
                    let accepted = Date()
                    do { _ = try connection.readLine(); exit(1) }
                    catch {
                        guard !connection.timedOut, Date().timeIntervalSince(accepted) < 1 else { exit(1) }
                    }
                    print("OAuth listener startup and silent callback receive deadlines passed")
                } catch { print(PrivacySafeDiagnostic.error(error)); exit(1) }
                sem.signal()
            }
            sem.wait(); return
        }
        if args.contains("--oauthtest") {
            guard OAuth.pkceChallenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM" else {
                print("OAuth PKCE S256 vector failed"); exit(1)
            }
            let sem = DispatchSemaphore(value: 0)
            Task {
                do {
                    let lb = try Loopback(expectedState: "xyz")
                    defer { lb.stop() }
                    let port = try await lb.start()
                    let w = Task { try await lb.wait(timeout: 10) }
                    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                    p.arguments = ["-s", "-o", "/dev/null", "http://localhost:\(port)/favicon.ico", "-o", "/dev/null", "http://localhost:\(port)/?code=bad&state=wrong", "-o", "/dev/null", "http://localhost:\(port)/?code=abc123&state=xyz"]
                    try p.run()
                    let params = try await w.value
                    guard params["code"] == "abc123", params["state"] == "xyz" else { throw MailError("Invalid state captured OAuth callback") }
                    print("OAuth callback ignores unrelated and mismatched-state requests")
                } catch { print(PrivacySafeDiagnostic.error(error)); exit(1) }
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
            } catch { print(PrivacySafeDiagnostic.error(error)) }
            return
        }
        let port = args.drop(while: { $0 != "--selftest" }).dropFirst().first.flatMap { Int($0) } ?? 11430
        var a = Account(preset: .custom, email: "me@test.dev", username: "me")
        a.imapHost = "127.0.0.1"; a.imapPort = port; a.imapSecurity = .none
        a.smtpHost = "127.0.0.1"; a.smtpPort = port + 1; a.smtpSecurity = .none
        do {
            let result = try IMAPSession.sync(a, "pw", mailbox: "INBOX", role: .inbox, known: nil)
            let snap = InboxSnapshot(messages: result.fetched, unseen: result.unseen)
            print("unseen:", snap.unseen)
                print("Diagnostic message count: \(snap.messages.count)")
            for m in snap.messages {
                _ = try IMAPSession.body(a, "pw", uid: m.uid)
                print("Body fetched; content omitted from diagnostics")
            }
            let fixtureTicket = MailboxActionEpochs().ticket(accountID: a.id, mailbox: "INBOX")
            try IMAPSession.trash(a, "pw", uid: snap.messages[0].uid, expectedValidity: result.uidValidity, actionTicket: fixtureTicket)
            print("trash ok")
            let raw = MIME.build(from: "me@test.dev", to: ["you@test.dev"], cc: [], subject: "Héllo wörld", body: "Hi there\nsecond line", inReplyTo: nil)
            try SMTP.send(a, "pw", from: "me@test.dev", to: ["you@test.dev"], raw: raw)
            print("smtp ok")
        } catch { print(PrivacySafeDiagnostic.error(error)); exit(1) }
    }
}
