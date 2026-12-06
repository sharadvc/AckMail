import Foundation

@MainActor enum AssistantOutcomeVerification {
    static func run(port: Int) async throws {
        guard (1024...65535).contains(port) else { throw MailError("Invalid fixture port") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackai-outcomes-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(directory)
        AppModel.testingStoreDirectory = directory
        LocalSearchIndex.testingDatabaseURL = directory.appendingPathComponent("index.sqlite")
        OfflineBodyStore.testingRootDirectory = directory.appendingPathComponent("bodies")
        var account = Account(preset: .custom, email: "bench@example.test", username: "fixture")
        account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
        let model = AppModel.phase0bFixture(accounts: [account], messageCount: 3, threaded: true)
        let old = UserDefaults.standard.object(forKey: "assistantReadsBodies")
        model.assistantReadsBodies = true
        defer {
            model.chat.stop(); model.chat.flushHistory(); model.flushComposerDraft()
            if let old { UserDefaults.standard.set(old, forKey: "assistantReadsBodies") }
            else { UserDefaults.standard.removeObject(forKey: "assistantReadsBodies") }
            AppModel.testingStoreDirectory = nil; LocalSearchIndex.testingDatabaseURL = nil; OfflineBodyStore.testingRootDirectory = nil
            try? FileManager.default.removeItem(at: directory)
        }
        let id = "\(account.id.uuidString)-INBOX-1"
        guard let seed = model.sourceMessage(id) else { throw MailError("Missing fixture seed") }
        for _ in 0..<500 where model.threadMessages(for: seed).count != 3 { try await Task.sleep(nanoseconds: 10_000_000) }
        guard model.threadMessages(for: seed).count == 3 else { throw MailError("Incomplete fixture thread") }
        let refusal = await model.agentRun("mark_read", ["id":id,"read":true])
        guard refusal.status == .refused, refusal.affectedIDs.isEmpty, model.sourceMessage(id)?.isRead == false else { throw MailError("Unapproved mutation was not refused") }
        let thread = await model.agentRun("read_thread", ["id":id,"limit":3])
        let failedID = "\(account.id.uuidString)-INBOX-2"
        guard thread.status == .partial, thread.coverage?.total == 3, thread.coverage?.bodiesRead == 2,
              thread.coverage?.previewFallbackIDs == [failedID], !thread.bodyEvidenceIDs.contains(failedID),
              thread.evidence.contains(.init(id:failedID,kind:.preview)) else { throw MailError("Thread preview fallback was presented as body evidence") }
        let clipped = await model.agentRun("read_message", ["id":"\(account.id.uuidString)-INBOX-3"])
        print("Clipped fixture: status=\(clipped.status.rawValue), truncated=\(clipped.coverage?.truncated == true), bodies=\(clipped.coverage?.bodiesRead ?? 0)")
        guard clipped.status == .partial, clipped.coverage?.truncated == true, clipped.coverage?.bodiesRead == 1 else { throw MailError("Clipped body was reported as a complete read") }
        let review = await model.agentRun("review_mail", ["query":"fixture","limit":3])
        guard review.status == .partial, review.coverage?.bodiesRead == 2,
              review.coverage?.failedIDs.contains(failedID) == true else { throw MailError("Review concealed a partial body read") }
        var outside = Account(preset: .custom, email: "outside@example.test", username: "fixture")
        outside.imapHost = "127.0.0.1"; outside.imapPort = port; outside.imapSecurity = .none
        model.accounts.append(outside)
        model.folders[account.id]?.append(Folder(name:"Unavailable",role:.other))
        model.folders[outside.id] = [Folder(name:"INBOX",role:.inbox)]
        model.chat.selectedAccountIDs = [account.id]
        let search = await model.agentRun("search_messages", ["query":"fixture","folder":"all"])
        guard search.status == .partial, search.evidence.count == 3,
              search.evidence.allSatisfy({ $0.id.hasPrefix(account.id.uuidString) }) else { throw MailError("Parallel search lost failure or account scope") }
        print("Native search: failed folder is partial; unselected account excluded")
        print("Native typed outcomes: refusal, preview fallback and partial reads passed")
    }
}
