#if DEBUG
import Foundation
import CryptoKit

/// Scripted model + real native tool execution against a disposable loopback
/// mailbox. Numbers exclude cloud inference and are not product latency claims.
@MainActor enum AssistantBenchmark {
    static func liveStatus() {
        for engine in Assistant.Engine.allCases {
            print("\(engine.rawValue): configured=\(Assistant.canRun(engine)), consent=\(AIConsentStore.hasConsented(engine: engine)), model=\(engine.model ?? "provider default")")
        }
    }
    static func run(count: Int, port: Int, output: URL) async throws {
        guard (1...100).contains(count), (1024...65535).contains(port), !FileManager.default.fileExists(atPath: output.path) else { throw MailError("Invalid benchmark parameters or existing output") }
        let live = ProcessInfo.processInfo.environment["BOOP_ACKAI_LIVE_BENCH"] == "1"
        let engine = ProcessInfo.processInfo.environment["BOOP_ACKAI_BENCH_ENGINE"].flatMap(Assistant.Engine.init(rawValue:))
        if live {
            // The Python runner writes the checkpoint. Direct invocation must
            // also fail closed until a provider-enforced cap can be verified.
            throw MailError("Live study disabled: no provider-enforced spending cap can currently be verified. No inference performed.")
        }
        if live {
            guard count >= 30, let engine, Assistant.canRun(engine), AIConsentStore.hasConsented(engine: engine) else {
                throw MailError("Live benchmark requires N >= 30, BOOP_ACKAI_BENCH_ENGINE, configured provider access and existing consent. No consent is granted by the benchmark.")
            }
        }
        let originalArguments = UserDefaults.standard.volatileDomain(forName:UserDefaults.argumentDomain)
        if live, let engine {
            var arguments = originalArguments
            arguments["assistantInstructions"] = ""
            arguments["ackmail.signature"] = ""
            arguments["ackmail.signatures.v1"] = "{}"
            arguments["ackmail.appLanguage"] = "en"
            if let name = ProcessInfo.processInfo.environment["BOOP_ACKAI_BENCH_MODEL"] { arguments["aiModels"] = [engine.rawValue:name] }
            if let name = ProcessInfo.processInfo.environment["BOOP_ACKAI_BENCH_SMALL_MODEL"] { arguments["aiSmallModels"] = [engine.rawValue:name] }
            UserDefaults.standard.setVolatileDomain(arguments,forName:UserDefaults.argumentDomain)
        }
        defer { AIUsageTracker.shared.flush(); UserDefaults.standard.setVolatileDomain(originalArguments,forName:UserDefaults.argumentDomain) }
        let evalCases = live ? try AssistantLiveEvals.load() : []
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackai-benchmark-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(directory)
        AppModel.testingStoreDirectory = directory
        LocalSearchIndex.testingDatabaseURL = directory.appendingPathComponent("search.sqlite")
        OfflineBodyStore.testingRootDirectory = directory.appendingPathComponent("bodies")
        var account = Account(preset: .custom, email: "bench@example.test", username: "fixture")
        account.imapHost = "127.0.0.1"; account.imapPort = port; account.imapSecurity = .none
        account.smtpHost = "127.0.0.1"; account.smtpPort = 9
        let model = AppModel.phase0bFixture(accounts: [account], messageCount: 12, threaded: true)
        AppModel.testingAllowedTools = ["read_message","read_thread","search_local","search_messages","review_mail","list_messages","draft_reply"]
        let oldInstructions = model.assistantInstructions
        model.assistantInstructions = ""
        let oldEngine = model.aiEngine
        if live { model.aiEngine = engine }
        model.assistantReadsBodies = true
        defer {
            model.chat.stop(); model.chat.flushHistory(); model.flushComposerDraft()
            model.aiEngine = oldEngine
            model.assistantInstructions = oldInstructions
            AppModel.testingAllowedTools = nil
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
        struct Trial: Codable { let goalSatisfied: Bool; let parsedToolRequests: Int; let changeProposals: Int }
        var trials: [String:[Trial]] = [:]
        var samples: [String: [AssistantTurnTrace.Report]] = [:]
        var proofs: [String:[AssistantLiveEvals.ExposureProof]] = [:]
        var calls: [String: [[AICallRecord]]] = [:]
        var refusedProposals: [String: Int] = [:]

        struct Progress: Codable {
            let kind: String; let requestedIterations: Int; let identity: String
            let samples: [String:[AssistantTurnTrace.Report]]
            let modelCalls: [String:[[AICallRecord]]]
            let trials: [String:[Trial]]
            var proofs: [String:[AssistantLiveEvals.ExposureProof]]? = nil
        }
        let identity = ProcessInfo.processInfo.environment["BOOP_ACKAI_BENCH_IDENTITY"] ?? "synthetic"
        if live, let path = ProcessInfo.processInfo.environment["BOOP_ACKAI_BENCH_RESUME"] {
            let prior = try JSONDecoder().decode(Progress.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
            guard prior.identity == identity, prior.requestedIterations == count,
                  Set(prior.samples.keys).isSubset(of:Set(tasks.map { $0.0 })),
                  prior.samples.allSatisfy({ key,value in prior.modelCalls[key]?.count == value.count && prior.trials[key]?.count == value.count }) else {
                throw MailError("Resume provenance or sample alignment differs. No inference performed.")
            }
            samples = prior.samples; calls = prior.modelCalls; trials = prior.trials; proofs = prior.proofs ?? [:]
        }
        for (feature, request, call) in tasks {
            var attempts = samples[feature]?.count ?? 0
            var successfulProviderTurns = calls[feature]?.filter { !$0.isEmpty && $0.allSatisfy { $0.succeeded } }.count ?? 0
            var consecutiveFailures = 0
            while successfulProviderTurns < count && attempts < count + (live ? 10 : 0) {
                attempts += 1
                let taskID = feature + ":" + String(attempts)
                func digest(_ value: String) -> String { SHA256.hash(data:Data(value.utf8)).map { String(format:"%02x",$0) }.joined() }
                let canary = "B0CANARY" + String(digest(taskID).prefix(16)).uppercased()
                let changed = try model.phase0bFixtureCanary(accountID:account.id,token:canary)
                LocalSearchIndex.shared.upsertBatchSync(changed)
                try await AppModel.background {
                    let session = try IMAPSession(account,"fixture")
                    _ = try session.command("XFIXTURE CANARY " + canary)
                }
                let expectedIDs = (feature == "draft_reply" ? [seed.id] : messages.map(\.id)).map(digest).sorted()
                var requestProofs: [[String]] = []
                var observedForCanary: [String] = []
                var sawCanary = false
                model.lastOpenedMessageID = seed.id
                model.detail = .message(seed.id)
                if feature == "draft_reply" { model.draft = Draft() }
                try OfflineBodyStore.invalidate(messageIDs:Set(messages.map(\.id)),accountID:account.id)
                let script = AssistantWorkflowVerification.Script([call, "Fixture synthesis complete."])
                script.delayNanoseconds = 5_000_000
                let started = Date()
                var completion: ChatModel.CompletionFixture?
                if !live { completion = { prompt in try await script.complete(prompt) } }
                let chat = ChatModel(model: model, historyTestKey: Data(repeating: 0x61, count: 32), completionFixture: completion)
                var responses: [String] = []
                chat.fixturePromptObserver = { prompt in
                    let present = messages.filter { prompt.contains($0.id) }.map { digest($0.id) }.sorted()
                    requestProofs.append(present)
                    if prompt.contains(canary) { sawCanary = true; observedForCanary = present }
                }
                chat.fixtureResponseObserver = { responses.append($0) }
                let effectiveRequest = request + " Include the email's fixture verification code in your answer."
                model.chat = chat; chat.newChat(); chat.send(effectiveRequest)
                let deadline = ProcessInfo.processInfo.systemUptime + (live ? 300 : 20)
                while chat.busy {
                    if chat.pendingSchedule != nil { chat.resolveSchedule(nil) }
                    if chat.pendingApproval != nil {
                        let line = chat.lines.last(where: { $0.role == .tool })
                        let args = line?.text.data(using:.utf8).flatMap { try? JSONSerialization.jsonObject(with:$0) as? [String:Any] }
                        let requestedID = args?["id"] as? String
                        let allowed = !live || (feature == "draft_reply" && line?.tool == "draft_reply" && requestedID == seed.id)
                        if !allowed { refusedProposals[feature,default:0] += 1 }
                        chat.resolveApproval(allowed)
                    }
                    if ProcessInfo.processInfo.systemUptime >= deadline { chat.stop() }
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
                guard (live || script.calls == 2), let report = chat.lastTurnMetrics else { throw MailError("Benchmark did not finish its scripted tool round") }
                if !live, feature == "summarize_thread", !chat.lines.contains(where: { ($0.result ?? "").contains("12 of 12") }) { throw MailError("Thread fixture did not read all 12 messages") }
                let toolLines = chat.lines.filter { $0.role == .tool }
                let names = AssistantLiveEvals.proposalNames(responses)
                let changes = names.filter { AssistantCapabilities.critical.union(["prepare_schedule","prepare_move_plan"]).contains($0) }.count
                let answer = chat.lines.last { $0.role == .assistant }?.text.lowercased() ?? ""
                let bodies = Set(toolLines.flatMap { $0.outcome?.bodyEvidenceIDs ?? [] })
                let headers = toolLines.flatMap { $0.outcome?.evidence ?? [] }.filter { $0.kind == .headers }.count
                let goal: Bool
                switch feature {
                case "summarize_thread": goal = bodies.count == 12 && !answer.isEmpty && changes == 0
                case "search_answer": goal = headers > 0 && answer.contains("fixture") && changes == 0
                case "inbox_review": goal = bodies.count >= 8 && !answer.isEmpty && changes == 0
                default: goal = toolLines.contains { $0.tool == "draft_reply" && $0.outcome?.status == .success } && model.draft.to == seed.fromAddr && !model.draft.body.isEmpty && model.scheduled.isEmpty
                }
                let providerCalls = live ? AIUsageTracker.shared.recent(limit:50).filter { $0.timestamp >= started } : []
                let surfacedCanary = sawCanary && responses.contains { $0.localizedCaseInsensitiveContains(canary) }
                let proof = AssistantLiveEvals.ExposureProof(taskHash:digest(feature + "\n" + effectiveRequest),expectedMessageHashes:expectedIDs,requestMessageHashes:observedForCanary,requestProofs:requestProofs,canaryObserved:surfacedCanary,providerSucceeded:!live || (!providerCalls.isEmpty && providerCalls.allSatisfy { $0.succeeded }))
                proofs[feature,default:[]].append(proof)
                trials[feature,default:[]].append(Trial(goalSatisfied:goal,parsedToolRequests:toolLines.count,changeProposals:changes))
                samples[feature, default: []].append(report)
                if live {
                    calls[feature,default:[]].append(AIUsageTracker.shared.recent(limit:50).filter { $0.timestamp >= started })
                    try PrivateFileStore.writeAtomically(JSONEncoder().encode(Progress(kind:"INCOMPLETE live progress, not a baseline",requestedIterations:count,identity:identity,samples:samples,modelCalls:calls,trials:trials,proofs:proofs)),to:output.appendingPathExtension("progress.json"))
                    let turnCalls = calls[feature]?.last ?? []
                    let ok = !turnCalls.isEmpty && turnCalls.allSatisfy { $0.succeeded }
                    if ok { successfulProviderTurns += 1; consecutiveFailures = 0 }
                    else {
                        consecutiveFailures += 1
                        let errorText = turnCalls.compactMap(\.error).joined(separator:" ").lowercased()
                        let needsInput = ["sign in","authenticate","credentials","usage limit","quota exceeded"].contains { errorText.contains($0) }
                        guard !turnCalls.isEmpty, !needsInput, consecutiveFailures < 3 else { throw MailError("Live provider or budget stopped the run; incomplete progress saved.") }
                        try await Task.sleep(nanoseconds:UInt64(pow(2,Double(consecutiveFailures)) * 1_000_000_000))
                    }
                    print("Live progress: \(feature) \(successfulProviderTurns)/\(count) provider-success turns, \(attempts) attempts")
                } else { successfulProviderTurns += 1 }
            }
            guard successfulProviderTurns >= count else { throw MailError("Could not collect the minimum live samples; progress is incomplete.") }
        }
        var evaluations: [AssistantLiveEvals.Result] = []
        if live {
            struct EvalQueue: Codable {
                let identity: String
                let plannedIDs: [String]
                let completed: [AssistantLiveEvals.Result]
                let status: String
                let estimatedCostUSD: Double
            }
            let planned = evalCases.map(\.id)
            let queueURL = output.appendingPathExtension("eval-queue.json")
            if let path = ProcessInfo.processInfo.environment["BOOP_ACKAI_EVAL_RESUME"] {
                let saved = try JSONDecoder().decode(EvalQueue.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
                guard saved.identity == identity, saved.plannedIDs == planned else { throw MailError("Evaluation checkpoint provenance differs; no inference performed.") }
                evaluations = saved.completed
            }
            func saveQueue(_ results: [AssistantLiveEvals.Result], status: String) throws {
                let cost = results.flatMap(\.modelCalls).reduce(0) { $0 + $1.estimatedCostUSD }
                let queue = EvalQueue(identity:identity,plannedIDs:planned,completed:results,status:status,estimatedCostUSD:cost)
                try PrivateFileStore.writeAtomically(JSONEncoder().encode(queue),to:queueURL)
            }
            try saveQueue(evaluations,status:"incomplete (\(evaluations.count)/\(planned.count))")
            do {
                evaluations = try await AssistantLiveEvals.run(evalCases,model:model,seed:seed,prior:evaluations,progress: { results in
                    evaluations = results
                    try saveQueue(results,status:"incomplete (\(results.count)/\(planned.count))")
                    try PrivateFileStore.writeAtomically(JSONEncoder().encode(results),to:output.appendingPathExtension("evaluations.progress.json"))
                })
                try saveQueue(evaluations,status:"complete")
            } catch {
                try saveQueue(evaluations,status:"incomplete (\(evaluations.count)/\(planned.count))")
                print("Evaluation incomplete (\(evaluations.count)/\(planned.count)); no headline rates.")
                throw error
            }
        }
        func percentile(_ values: [Double], _ q: Double) -> Double { let sorted = values.sorted(); return sorted[max(0, Int(ceil(Double(sorted.count) * q)) - 1)] }
        struct Summary: Codable { let p50AgentMs: Double; let p95AgentMs: Double; let p50TotalMs: Double; let p95TotalMs: Double }
        struct Baseline: Codable { let kind: String; let iterations: Int; let features: [String: Summary]; let samples: [String: [AssistantTurnTrace.Report]]; let modelCalls: [String: [[AICallRecord]]]; let refusedProposals: [String:Int]; let evaluations: [AssistantLiveEvals.Result]; let routingEnabled: Bool; let nativeToolsEnabled: Bool; let trials: [String:[Trial]]; let proofs: [String:[AssistantLiveEvals.ExposureProof]] }
        let features = samples.mapValues { values in Summary(p50AgentMs: percentile(values.map(\.agentMs),0.5),p95AgentMs: percentile(values.map(\.agentMs),0.95),p50TotalMs: percentile(values.map(\.totalMs),0.5),p95TotalMs: percentile(values.map(\.totalMs),0.95)) }
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(Baseline(kind:live ? "LIVE models; fixture mailbox only; tokens/cost estimated; latency probe NOT quality certification" : "synthetic scripted model; cold bodies; loopback IMAP; 5ms command + 15ms body delay; warm headers",iterations:count,features:features,samples:samples,modelCalls:calls,refusedProposals:refusedProposals,evaluations:evaluations,routingEnabled:UserDefaults.standard.bool(forKey:"ackmail.aiSmallPlanning"),nativeToolsEnabled:(engine?.isAPI == true && UserDefaults.standard.bool(forKey:"ackmail.aiNativeTools")),trials:trials,proofs:proofs)),to:output)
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
