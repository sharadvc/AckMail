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
            print("Summary Unicode chunking, context retries and failure handling OK")
        } catch { print("Summary test failed: \(error.localizedDescription)"); exit(1) }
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
            defer { OfflineBodyStore.remove(accountID: account.id) }
            OfflineBodyStore.write(Data("Message-ID: <old-reader@example>\r\nContent-Type: text/plain\r\n\r\nOld body".utf8), for: readerMessage.id, accountID: account.id)
            model.open(readerMessage)
            for _ in 0..<100 where model.bodyLoading { try await Task.sleep(nanoseconds: 10_000_000) }
            guard model.body?.text?.contains("Old body") == true else { throw MailError("Offline reader did not open cached text") }
            readerMessage.messageID = "<new-reader@example>"
            OfflineBodyStore.write(Data("Message-ID: <new-reader@example>\r\nContent-Type: text/plain\r\n\r\nNew body".utf8), for: readerMessage.id, accountID: account.id)
            model.open(readerMessage)
            guard model.body == nil else { throw MailError("Reader reused another message's parsed body") }
            for _ in 0..<100 where model.bodyLoading { try await Task.sleep(nanoseconds: 10_000_000) }
            guard model.body?.text?.contains("New body") == true else { throw MailError("Reader identity recovery failed") }
            model.open(readerMessage)
            guard model.body?.text?.contains("New body") == true, !model.bodyLoading else { throw MailError("Repeated reader open was not immediate") }
            let other = Account(preset: .custom, email: "other-scope@example.net", username: "other")
            model.accounts = [account, other]
            model.filter = account.id
            guard model.agentAccountScope("").accounts.map(\.id) == [account.id],
                  model.agentAccountScope(other.email).error != nil,
                  model.agentAccountScope("all").error != nil else { throw MailError("Selected account scope escaped") }
            model.chat.prepareRequestScope(accountID: account.id)
            model.chat.busy = true
            model.filter = other.id
            guard model.agentAccountScope("").accounts.map(\.id) == [account.id],
                  !model.agentPrompt(transcript: []).contains(other.email) else { throw MailError("In-flight scope changed with sidebar selection") }
            model.chat.busy = false
            model.chat.lines.append(ChatModel.Line(role: .user, text: "Scope fixture"))
            let previousConversation = model.chat.activeConversationID
            model.chat.prepareRequestScope(accountID: other.id)
            guard model.chat.lines.isEmpty, model.chat.activeConversationID != previousConversation else { throw MailError("Account switch reused prior conversation context") }
            model.filter = UUID()
            guard model.agentAccountScope("").accounts.isEmpty, model.agentAccountScope("").error != nil else { throw MailError("Removed selected account fell back to all") }
            model.filter = nil
            guard model.agentAccountScope("").accounts.count == 2,
                  model.agentAccountScope(other.email).accounts.map(\.id) == [other.id] else { throw MailError("All-account scope cannot narrow correctly") }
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
            let deniedSchedule = await model.agentRun("schedule_send", arguments)
            guard deniedSchedule.hasPrefix("Approval required"), model.scheduled.isEmpty else { throw MailError("Scheduling bypassed approval") }
            let token = model.makeAgentApproval("schedule_send", arguments)
            let scheduledResult = await model.agentRun("schedule_send", arguments, approval: token)
            guard scheduledResult.hasPrefix("Scheduled"), let approved = model.scheduled.first,
                  approved.subject == "Edited subject", approved.body == "Edited body", approved.accountID == account.id else { throw MailError("Schedule did not persist approved fields") }
            let replay = await model.agentRun("schedule_send", arguments, approval: token)
            guard replay.hasPrefix("Approval required"), model.scheduled.count == 1 else { throw MailError("Approval replay duplicated a send") }
            let wrongArguments: [String: Any] = ["account": account.email, "to": "changed@example.com", "subject": "Changed", "body": "changed"]
            let mismatched = await model.agentRun("send_email", wrongArguments, approval: model.makeAgentApproval("schedule_send", arguments))
            guard mismatched.hasPrefix("Approval required") else { throw MailError("Approval was reused for a different operation") }
            let deniedCancel = await model.agentRun("cancel_scheduled", ["id": approved.id.uuidString, "approved": true])
            guard deniedCancel.hasPrefix("Approval required"), model.scheduled.count == 1 else { throw MailError("Tool JSON granted itself approval") }
            let listing = await model.agentRun("list_mail_activity", [:])
            guard listing.contains("Edited subject"), listing.contains("Scheduled sends (1)") else { throw MailError("Assistant cannot inspect its own queue") }
            model.filter = other.id
            guard !(await model.agentRun("list_scheduled", [:])).contains("Edited subject") else { throw MailError("Scheduled listing escaped account scope") }
            model.filter = nil
            let cancellation: [String: Any] = ["id": approved.id.uuidString]
            _ = await model.agentRun("cancel_scheduled", cancellation, approval: model.makeAgentApproval("cancel_scheduled", cancellation))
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
        } catch { print("Model test failed: \(error.localizedDescription)"); exit(1) }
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
                OfflineBodyStore.remove(accountID: account.id)
                try? FileManager.default.removeItem(at: directory)
                if let previousPrivacy { defaults.set(previousPrivacy, forKey: "assistantReadsBodies") } else { defaults.removeObject(forKey: "assistantReadsBodies") }
            }
            let model = AppModel()
            try await Task.sleep(nanoseconds: 200_000_000)
            model.accounts = [account]
            model.folders[account.id] = [Folder(name: "INBOX", role: .inbox)]
            model.assistantReadsBodies = true
            let result = await model.agentRun("review_mail", ["query": "from:sender", "limit": 2])
            guard result.components(separatedBy: "Verified message content").count == 3,
                  result.contains("End of message.\nHello"), result.contains("Scheduled sends (0)"),
                  result.contains("Follow-up reminders (0)"), !result.contains("Could not read") else { throw MailError("Review stopped at headers or omitted app activity: \(String(result.prefix(500)))") }
            model.assistantReadsBodies = false
            let privateResult = await model.agentRun("review_mail", ["query": "from:sender", "limit": 2])
            guard !privateResult.contains("End of message.\nHello"), privateResult.contains("turned off") else { throw MailError("Mail review bypassed body privacy") }
            for tool in AssistantCapabilities.critical {
                let denied = await model.agentRun(tool, ["approved": true])
                guard denied.hasPrefix("Approval required") else { throw MailError("Missing execution approval gate for \(tool)") }
            }
            print("Combined mail review reads verified bodies, lists activity, respects privacy and gates every critical tool OK")
        } catch { print("Review test failed: \(error.localizedDescription)"); exit(1) }
    }

    static func featureTest() {
        do {
            guard AssistantCapabilities.needsBriefing("Review my mail for today and give me a plan"),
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
            let historyDir = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-history-test-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: historyDir) }
            let historyURL = historyDir.appendingPathComponent("history.json")
            try ChatHistoryFileStore.write(Data("first".utf8), to: historyURL)
            try ChatHistoryFileStore.write(Data("second".utf8), to: historyURL)
            let savedHistory = try ChatHistoryFileStore.read(from: historyURL)
            let rawDisk = try Data(contentsOf: historyURL)
            let permissions = (try FileManager.default.attributesOfItem(atPath: historyURL.path)[.posixPermissions] as? NSNumber)?.intValue
            guard savedHistory == Data("second".utf8), rawDisk != savedHistory, permissions == 0o600 else {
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
            guard !OfflineBodyStore.matches(Data("Message-ID: <cached@example>.other\r\n\r\nWrong".utf8), expectedMessageID: "<cached@example>"),
                  !OfflineBodyStore.matches(Data("Subject: Missing identity\r\n\r\nText".utf8), expectedMessageID: "<cached@example>") else {
                throw MailError("Reader identity accepted a partial or missing Message-ID")
            }
            guard OfflineBodyStore.matches(Data("Subject: Folded\r\nMessage-ID:\r\n \t<folded@example>\r\n\r\nText".utf8), expectedMessageID: "<folded@example>"),
                  !OfflineBodyStore.matches(Data("Subject: No ID\r\n\r\nMessage-ID: <forged@example>".utf8), expectedMessageID: "<forged@example>") else {
                throw MailError("Folded header handling or body/header separation failed")
            }
            let tracking = "<img width='1' height='1' src='https://tracker.example/pixel'><img src='https://images.example/photo.png'>"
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

    /// Measures the real IMAP backfill calls against the isolated loopback fixture.
    static func backfillBenchmark() {
        var account = Account(preset: .custom, email: "bench@example.test", username: "bench")
        account.imapHost = "127.0.0.1"; account.imapPort = 11441; account.imapSecurity = .none
        var known: Set<UInt32> = []
        let start = CFAbsoluteTimeGetCurrent()
        var batches = 0
        do {
            while true {
                let result = try IMAPSession.backfill(account, "test", mailbox: "Custom", role: .other, known: known, expectedValidity: 7, includeFlags: batches == 0)
                batches += 1
                known.formUnion(result.messages.map(\.uid))
                if result.remaining == 0 { break }
            }
            guard known.count == 235 else { print("Backfill benchmark incomplete: \(known.count)"); exit(1) }
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            print(String(format: "backfill_messages=%d batches=%d elapsed_ms=%.2f messages_per_second=%.2f", known.count, batches, elapsed * 1000, Double(known.count) / elapsed))
        } catch { print("Backfill benchmark failed: \(error)"); exit(1) }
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
            if args.contains("--movevaliditytest") {
                let operations: [() throws -> Void] = [
                    { try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: 7) },
                    { _ = try IMAPSession.moveMany(account, "test", uids: [2, 3], from: "INBOX", to: "Archive", expectedValidity: 7) },
                    { try IMAPSession.setRead(account, "test", uid: 1, mailbox: "INBOX", read: true, expectedValidity: 7) },
                ]
                for operation in operations {
                    do {
                        try operation()
                        print("A mutation proceeded with an unconfirmed UIDVALIDITY.")
                        exit(1)
                    } catch {
                        guard error.localizedDescription.contains("mailbox identity could not be confirmed") else {
                            print("Unexpected mutation error: \(error.localizedDescription)")
                            exit(1)
                        }
                    }
                }
                return
            }
            if args.contains("--movemissing") {
                do {
                    try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: 7)
                    fatalError("Missing message was reported as moved")
                } catch {
                    guard error.localizedDescription.contains("no longer") else { fatalError("Unexpected failure: \(error)") }
                    print("Missing message rejected")
                    return
                }
            }
            do {
                try IMAPSession.move(account, "test", uid: 1, from: "INBOX", to: "Archive", expectedValidity: 7)
                let result = try IMAPSession.moveMany(account, "test", uids: [2, 3], from: "INBOX", to: "Archive", expectedValidity: 7)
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
