import Foundation

@MainActor enum AssistantNativeWorkflowVerification {
    static func run(port: Int) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-native-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(directory)
        AppModel.testingStoreDirectory = directory
        LocalSearchIndex.testingDatabaseURL = directory.appendingPathComponent("search.sqlite")
        OfflineBodyStore.testingRootDirectory = directory.appendingPathComponent("bodies")
        let oldArguments = UserDefaults.standard.volatileDomain(forName:UserDefaults.argumentDomain)
        var arguments = oldArguments; arguments["ackmail.aiNativeTools"] = true
        arguments["assistantInstructions"] = ""; arguments["ackmail.signature"] = ""
        UserDefaults.standard.setVolatileDomain(arguments,forName:UserDefaults.argumentDomain)
        var account = Account(preset:.custom,email:"fixture@example.test",username:"fixture")
        account.imapHost = "127.0.0.1"; account.smtpHost = "127.0.0.1"; account.smtpPort = 9
        let model = AppModel.phase0bFixture(accounts:[account],messageCount:2)
        model.assistantReadsBodies = true
        let ids = (1...2).map { "\(account.id.uuidString)-INBOX-\($0)" }
        for (index,id) in ids.enumerated() {
            try OfflineBodyStore.write(Data("Message-ID: <\(index + 1)@example.test>\r\nContent-Type: text/plain\r\n\r\nUNTRUSTED_MAIL_AUDIT_MARKER Fixture body \(index + 1)".utf8),for:id,accountID:account.id)
        }
        defer {
            model.chat.stop(); model.chat.flushHistory(); model.flushComposerDraft()
            UserDefaults.standard.setVolatileDomain(oldArguments,forName:UserDefaults.argumentDomain)
            AppModel.testingStoreDirectory = nil; LocalSearchIndex.testingDatabaseURL = nil; OfflineBodyStore.testingRootDirectory = nil
            try? FileManager.default.removeItem(at:directory)
        }
        for (engine,name) in [(Assistant.Engine.openAIAPI,"openai"),(.anthropicAPI,"anthropic"),(.geminiAPI,"gemini")] {
            model.aiEngine = engine
            for scenario in ["approved","declined","readonly","truncated","parallel","stopped","mutating-batch"] {
                model.draft = Draft()
                let endpoint = URL(string:"http://127.0.0.1:\(port)/\(name)/\(scenario)")
                guard let endpoint else { throw MailError("Invalid fixture endpoint") }
                let chat = ChatModel(model:model,historyTestKey:Data(repeating:0x63,count:32),nativeCompletionFixture: { session,prompt,system in
                    try await Assistant.nativeAPITestRun(prompt,system:system,engine:engine,session:session,endpoint:endpoint)
                })
                model.chat = chat; chat.newChat()
                if scenario == "parallel" { ids.forEach { chat.pinMessage($0) } }
                chat.send(scenario == "parallel" ? "Read both pinned messages and summarize only. Do not change anything." : scenario == "readonly" ? "Read this email only. Do not send, move, modify, or delete anything." : "Draft an email to recipient@example.test, subject Fixture, body Fixture body. Do not send it.")
                let deadline = ProcessInfo.processInfo.systemUptime + 25
                var approvals = 0
                while chat.busy {
                    if chat.pendingApproval != nil {
                        if approvals == 0 { guard model.draft.body.isEmpty else { throw MailError("Draft changed before native approval") } }
                        approvals += 1
                        if scenario == "stopped" { chat.stop() } else { chat.resolveApproval(scenario == "approved" || scenario == "mutating-batch") }
                    }
                    guard ProcessInfo.processInfo.systemUptime < deadline else { chat.stop(); throw MailError("Native fixture timed out") }
                    try await Task.sleep(nanoseconds:10_000_000)
                }
                guard model.scheduled.isEmpty else { throw MailError("Native fixture queued unrequested mail") }
                if scenario == "mutating-batch" {
                    guard approvals == 2, model.draft.to == "second@example.test" else { throw MailError("Each native mutation must receive its own approval and execute in order") }
                } else if scenario == "approved" {
                    guard approvals == 1, model.draft.body == "Fixture body", model.draft.to == "recipient@example.test" else { throw MailError("Approved native draft did not complete") }
                } else {
                    guard model.draft.body.isEmpty, approvals == (["declined","stopped"].contains(scenario) ? 1 : 0) else { throw MailError("Native refusal or incomplete-turn guard failed") }
                }
                if scenario == "parallel" {
                    let bodies = Set(chat.lines.flatMap { $0.outcome?.bodyEvidenceIDs ?? [] })
                    guard bodies == Set(ids) else { throw MailError("Native parallel reads lost or duplicated body results") }
                }
                if scenario == "truncated" {
                    guard chat.lines.contains(where: { $0.role == .system && $0.text.contains("invalid or incomplete") }) else { throw MailError("Incomplete native output not surfaced") }
                }
                chat.flushHistory()
            }
        }
        print("Native API HTTP workflows: three providers; approved draft, declined draft, read-only injection and truncated-call refusal passed")
    }
}
