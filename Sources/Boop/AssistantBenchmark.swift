#if DEBUG
import Foundation

/// Scripted model + real native tool execution against a disposable loopback
/// mailbox. Numbers exclude cloud inference and are not product latency claims.
@MainActor enum AssistantBenchmark {
    static func run(count: Int, port: Int, output: URL) async throws {
        guard (1...100).contains(count), (1024...65535).contains(port), !FileManager.default.fileExists(atPath: output.path) else { throw MailError("Invalid benchmark parameters or existing output") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackai-benchmark-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(directory)
        AppModel.testingStoreDirectory = directory
        LocalSearchIndex.testingDatabaseURL = directory.appendingPathComponent("search.sqlite")
        OfflineBodyStore.testingRootDirectory = directory.appendingPathComponent("bodies")
        var account = Account(preset: .custom, email: "bench@example.test", username: "fixture")
        account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
        account.smtpHost = "127.0.0.1"; account.smtpPort = 9
        let model = AppModel.phase0bFixture(accounts: [account], messageCount: 12, threaded: true)
        let old = UserDefaults.standard.object(forKey: "assistantReadsBodies")
        model.assistantReadsBodies = true
        defer {
            model.chat.stop(); model.chat.flushHistory(); model.flushComposerDraft()
            if let old { UserDefaults.standard.set(old, forKey: "assistantReadsBodies") }
            else { UserDefaults.standard.removeObject(forKey: "assistantReadsBodies") }
            AppModel.testingStoreDirectory = nil; LocalSearchIndex.testingDatabaseURL = nil; OfflineBodyStore.testingRootDirectory = nil
            try? FileManager.default.removeItem(at: directory)
        }
        guard let seed = model.sourceMessage("\(account.id.uuidString)-INBOX-1") else { throw MailError("Fixture seed missing") }
        for _ in 0..<500 where model.threadMessages(for: seed).count != 12 { try await Task.sleep(nanoseconds: 10_000_000) }
        guard model.threadMessages(for: seed).count == 12 else { throw MailError("Fixture did not construct a complete thread") }
        let messages = (1...12).compactMap { model.sourceMessage("\(account.id.uuidString)-INBOX-\($0)") }
        LocalSearchIndex.shared.upsertBatchSync(messages)
        func tool(_ name: String, _ args: [String: Any]) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: args, options: [.sortedKeys])
            return "<tool name=\"\(name)\">\(String(decoding: data, as: UTF8.self))</tool>"
        }
        let tasks: [(String, String, String)] = [
            ("summarize_thread", "Summarize the fixture thread.", try tool("read_thread", ["id":seed.id,"limit":12])),
            ("search_answer", "Find fixture mail and answer using its headers.", try tool("search_local", ["query":"Fixture"])),
            ("inbox_review", "Review the fixture inbox.", try tool("review_mail", ["query":"fixture","limit":8])),
            ("draft_reply", "Prepare an unsent reply to this email.", try tool("draft_reply", ["id":seed.id,"body":"Fixture reply"]))
        ]
        var samples: [String: [AssistantTurnTrace.Report]] = [:]
        for (feature, request, call) in tasks {
            for _ in 0..<count {
                try OfflineBodyStore.remove(accountID: account.id)
                let script = AssistantWorkflowVerification.Script([call, "Fixture synthesis complete."])
                script.delayNanoseconds = 5_000_000
                let chat = ChatModel(model: model, historyTestKey: Data(repeating: 0x61, count: 32), completionFixture: { try await script.complete($0) })
                model.chat = chat; chat.newChat(); chat.send(request)
                let deadline = ProcessInfo.processInfo.systemUptime + 20
                while chat.busy {
                    if chat.pendingApproval != nil { chat.resolveApproval(true) }
                    guard ProcessInfo.processInfo.systemUptime < deadline else { chat.stop(); throw MailError("Benchmark exceeded fixture deadline") }
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
                guard script.calls == 2, let report = chat.lastTurnMetrics,
                      chat.lines.contains(where: { $0.role == .tool && $0.result != nil }) else { throw MailError("Benchmark did not finish its scripted tool round") }
                if feature == "summarize_thread", !chat.lines.contains(where: { ($0.result ?? "").contains("12 of 12") }) { throw MailError("Thread fixture did not read all 12 messages") }
                samples[feature, default: []].append(report)
            }
        }
        func percentile(_ values: [Double], _ q: Double) -> Double { let sorted = values.sorted(); return sorted[max(0, Int(ceil(Double(sorted.count) * q)) - 1)] }
        struct Summary: Codable { let p50AgentMs: Double; let p95AgentMs: Double; let p50TotalMs: Double; let p95TotalMs: Double }
        struct Baseline: Codable { let kind: String; let iterations: Int; let features: [String: Summary]; let samples: [String: [AssistantTurnTrace.Report]] }
        let features = samples.mapValues { values in Summary(p50AgentMs: percentile(values.map(\.agentMs),0.5),p95AgentMs: percentile(values.map(\.agentMs),0.95),p50TotalMs: percentile(values.map(\.totalMs),0.5),p95TotalMs: percentile(values.map(\.totalMs),0.95)) }
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(Baseline(kind:"synthetic scripted model; cold bodies; loopback IMAP; 5ms command + 15ms body delay; warm headers",iterations:count,features:features,samples:samples)),to:output)
        print("feature | p50 agent ms | p95 agent ms | p50 total ms | p95 total ms")
        for name in features.keys.sorted() { if let v=features[name] { print("\(name) | \(v.p50AgentMs) | \(v.p95AgentMs) | \(v.p50TotalMs) | \(v.p95TotalMs)") } }
    }
    static func search(count: Int, port: Int, output: URL) async throws {
        guard (1...100).contains(count), (1024...65535).contains(port), !FileManager.default.fileExists(atPath: output.path) else { throw MailError("Invalid search benchmark parameters") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackai-search-benchmark-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(directory)
        AppModel.testingStoreDirectory = directory
        LocalSearchIndex.testingDatabaseURL = directory.appendingPathComponent("search.sqlite")
        OfflineBodyStore.testingRootDirectory = directory.appendingPathComponent("bodies")
        let accounts = (1...2).map { index -> Account in
            var account = Account(preset: .custom, email: "bench\(index)@example.test", username: "fixture")
            account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
            return account
        }
        let model = AppModel.phase0bFixture(accounts: accounts, messageCount: 12)
        for account in accounts { model.folders[account.id] = [Folder(name:"INBOX",role:.inbox),Folder(name:"Archive",role:.archive)] }
        defer {
            model.chat.stop(); model.chat.flushHistory(); model.flushComposerDraft()
            AppModel.testingStoreDirectory = nil; LocalSearchIndex.testingDatabaseURL = nil; OfflineBodyStore.testingRootDirectory = nil
            try? FileManager.default.removeItem(at: directory)
        }
        var samples: [Double] = []
        for _ in 0..<count {
            let start = ProcessInfo.processInfo.systemUptime
            let result = await model.agentRun("search_messages", ["query":"fixture","folder":"all","limit":100])
            samples.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            guard result.status == .success, result.coverage?.total == 48, result.evidence.count == 48, Set(result.evidence.map(\.id)).count == 48 else { throw MailError("Search benchmark lost or duplicated results") }
        }
        let sorted = samples.sorted()
        struct Result: Codable { let kind: String; let samplesMs: [Double]; let p50Ms: Double; let p95Ms: Double }
        let result = Result(kind:"synthetic native search; 2 accounts x 2 folders x 12 headers; loopback 5ms command delay",samplesMs:samples,p50Ms:sorted[Int(ceil(Double(count)*0.5))-1],p95Ms:sorted[Int(ceil(Double(count)*0.95))-1])
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(result),to:output)
        print("multi_account_folder_search | \(result.p50Ms) | \(result.p95Ms)")
    }

}
#endif
