import Foundation
import IOKit.ps

enum TriageClass: String, Codable, CaseIterable, Identifiable {
    case needsReply = "needs_reply"
    case waitingOnThem = "waiting_on_them"
    case fyi = "fyi"
    case lowPriority = "low_priority"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .needsReply: return "Needs reply"
        case .waitingOnThem: return "Waiting on them"
        case .fyi: return "FYI"
        case .lowPriority: return "Low priority"
        }
    }
}

enum DraftOutcome: String, Codable {
    case pending
    case sentUnedited
    case sentEdited
    case discarded
}

struct DraftSuggestion: Codable, Identifiable, Equatable {
    let id: String // message.id
    let messageID: String
    let subject: String
    let sender: String
    let draftBody: String
    let createdAt: Date
    var outcome: DraftOutcome
}

struct ExtractedCommitment: Codable, Identifiable, Equatable {
    let id: String
    let sentMessageID: String
    let subject: String
    let recipient: String
    let phrase: String
    let suggestedDueDate: Date
    var confirmed: Bool
    var dismissed: Bool
}

struct DailyBrief: Codable, Equatable {
    let dayKey: String
    let generatedAt: Date
    let summary: String
    let needsReplyCount: Int
    let waitingCount: Int
    let deadlineNotes: [String]
}

struct ProactiveStoreState: Codable {
    var schemaVersion: Int = 1
    var triageByMessageID: [String: TriageClass] = [:]
    var draftsByMessageID: [String: DraftSuggestion] = [:]
    var commitments: [ExtractedCommitment] = []
    var dailyBrief: DailyBrief?
    var draftQualityStats: [String: Int] = [:] // outcome.rawValue -> count
}

/// Off-main-thread proactive inbox engine: background triage, reply pre-drafting, commitment extraction, and daily brief.
/// All model calls route through Assistant.run -> AIUsageTracker and obey per-feature toggles, daily caps, and battery/Low Power throttling.
final class ProactiveInboxEngine {
    static let shared = ProactiveInboxEngine()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.sharad.boop.proactive", qos: .utility)
    private let fileURL: URL
    private var state = ProactiveStoreState()
    private var activeTask: Task<Void, Never>?

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop")
            try? PrivateFileStore.secureDirectory(dir)
            self.fileURL = dir.appendingPathComponent("proactive-state.json")
        }
        load()
    }

    // MARK: - Feature Toggles & Power Throttling

    static var triageEnabled: Bool {
        UserDefaults.standard.object(forKey: "ackmail.bg.triage") as? Bool ?? true
    }
    static var preDraftEnabled: Bool {
        UserDefaults.standard.object(forKey: "ackmail.bg.predraft") as? Bool ?? true
    }
    static var commitmentsEnabled: Bool {
        UserDefaults.standard.object(forKey: "ackmail.bg.commitments") as? Bool ?? true
    }
    static var dailyBriefEnabled: Bool {
        UserDefaults.standard.object(forKey: "ackmail.bg.dailyBrief") as? Bool ?? true
    }

    static var isThrottledForPower: Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String? else {
            return false
        }
        return type == kIOPSBatteryPowerValue
    }

    // MARK: - State Accessors

    func triage(for messageID: String) -> TriageClass? {
        lock.lock(); defer { lock.unlock() }
        return state.triageByMessageID[messageID]
    }

    func setTriage(_ value: TriageClass, for messageID: String) {
        lock.lock()
        state.triageByMessageID[messageID] = value
        let snap = state
        lock.unlock()
        persist(snap)
    }

    func draftSuggestion(for messageID: String) -> DraftSuggestion? {
        lock.lock(); defer { lock.unlock() }
        guard let d = state.draftsByMessageID[messageID], d.outcome == .pending else { return nil }
        return d
    }

    func saveDraftSuggestion(_ draft: DraftSuggestion) {
        lock.lock()
        state.draftsByMessageID[draft.messageID] = draft
        let snap = state
        lock.unlock()
        persist(snap)
    }

    func recordDraftOutcome(messageID: String, outcome: DraftOutcome) {
        lock.lock()
        state.draftsByMessageID[messageID]?.outcome = outcome
        state.draftQualityStats[outcome.rawValue, default: 0] += 1
        let snap = state
        lock.unlock()
        persist(snap)
    }

    func draftQualityStats() -> [String: Int] {
        lock.lock(); defer { lock.unlock() }
        return state.draftQualityStats
    }

    func pendingCommitments() -> [ExtractedCommitment] {
        lock.lock(); defer { lock.unlock() }
        return state.commitments.filter { !$0.confirmed && !$0.dismissed }
    }

    func confirmCommitment(id: String) {
        lock.lock()
        if let idx = state.commitments.firstIndex(where: { $0.id == id }) {
            state.commitments[idx].confirmed = true
        }
        let snap = state
        lock.unlock()
        persist(snap)
    }

    func dismissCommitment(id: String) {
        lock.lock()
        if let idx = state.commitments.firstIndex(where: { $0.id == id }) {
            state.commitments[idx].dismissed = true
        }
        let snap = state
        lock.unlock()
        persist(snap)
    }

    func cachedDailyBrief(for date: Date = Date()) -> DailyBrief? {
        let key = AIUsageTracker.dayKey(for: date)
        lock.lock(); defer { lock.unlock() }
        guard let brief = state.dailyBrief, brief.dayKey == key else { return nil }
        return brief
    }

    func saveDailyBrief(_ brief: DailyBrief) {
        lock.lock()
        state.dailyBrief = brief
        let snap = state
        lock.unlock()
        persist(snap)
    }

    // MARK: - Commitment Extraction (Local fast detector)

    private static let commitmentPatterns: [String] = [
        "i'll send", "i will send", "i'll share", "i will share", "i'll follow up", "i will follow up",
        "i'll get back", "i will get back", "will send you", "will share by", "expect to have this by",
        "i'll reply by", "let me get back to you"
    ]

    static func detectCommitment(in sent: MailMessage, bodyText: String? = nil) -> ExtractedCommitment? {
        let text = ((bodyText ?? "") + "\n" + sent.subject + "\n" + sent.preview).lowercased()
        guard let hit = commitmentPatterns.first(where: { text.contains($0) }) else { return nil }
        let baseDate = sent.date ?? Date()
        let dueDays: Double = text.contains("tomorrow") ? 1 : (text.contains("next week") ? 7 : 2)
        return ExtractedCommitment(
            id: "commit:\(sent.id)",
            sentMessageID: sent.id,
            subject: sent.subject,
            recipient: sent.toAddresses ?? "",
            phrase: hit,
            suggestedDueDate: baseDate.addingTimeInterval(dueDays * 86_400),
            confirmed: false,
            dismissed: false
        )
    }

    func scanSentCommitments(_ sentMessages: [MailMessage]) {
        guard Self.commitmentsEnabled else { return }
        lock.lock()
        let existingIDs = Set(state.commitments.map(\.id))
        lock.unlock()
        var newlyFound: [ExtractedCommitment] = []
        for msg in sentMessages.prefix(40) {
            if existingIDs.contains("commit:\(msg.id)") { continue }
            if let found = Self.detectCommitment(in: msg) {
                newlyFound.append(found)
            }
        }
        guard !newlyFound.isEmpty else { return }
        lock.lock()
        state.commitments.insert(contentsOf: newlyFound, at: 0)
        if state.commitments.count > 60 { state.commitments = Array(state.commitments.prefix(60)) }
        let snap = state
        lock.unlock()
        persist(snap)
    }

    // MARK: - Background Triage + Pre-Draft Pipeline

    func scheduleBackgroundTriage(messages: [MailMessage], ownAddresses: Set<String>, engine: Assistant.Engine?) {
        guard Self.triageEnabled, AIUsageTracker.shared.canRunBackgroundCall() else { return }
        let batchLimit = Self.isThrottledForPower ? 3 : 8
        let unseenCandidates = messages.filter { msg in
            let key = msg.messageID.isEmpty ? msg.id : msg.messageID
            return triage(for: key) == nil
        }.prefix(batchLimit)
        let batch = Array(unseenCandidates)
        guard !batch.isEmpty else { return }

        activeTask?.cancel()
        activeTask = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            // Fast deterministic triage first for obvious automated/promo mail (0 model calls!)
            var needModel: [MailMessage] = []
            for m in batch {
                if Task.isCancelled { return }
                let key = m.messageID.isEmpty ? m.id : m.messageID
                if MailClassification.isPromotionalOffer(m) {
                    self.setTriage(.lowPriority, for: key)
                } else if MailClassification.isAutomated(m) {
                    self.setTriage(.fyi, for: key)
                } else if MailClassification.importanceReason(m, ownAddresses: ownAddresses) != nil {
                    needModel.append(m)
                } else {
                    self.setTriage(.fyi, for: key)
                }
            }
            guard !needModel.isEmpty, AIUsageTracker.shared.canRunBackgroundCall() else { return }
            let listing = needModel.map { m in
                let key = m.messageID.isEmpty ? m.id : m.messageID
                return "KEY:\(key) | FROM:\(m.sender) <\(m.fromAddr)> | SUBJ:\(m.subject) | PREVIEW:\(String(m.preview.prefix(180)))"
            }.joined(separator: "\n")
            let prompt = """
            Classify each email into exactly one of: needs_reply, waiting_on_them, fyi, low_priority.
            Reply with one line per email: KEY=<key> CLASS=<class>
            Emails:
            \(listing)
            """
            guard let raw = try? await Assistant.run(prompt, engine: engine, timeout: 35, purpose: "bg_triage", isBackground: true, tier: .small) else { return }
            var needsReplyMessages: [MailMessage] = []
            for line in raw.components(separatedBy: .newlines) {
                guard let keyRange = line.range(of: "KEY="), let classRange = line.range(of: "CLASS=") else { continue }
                let key = String(line[keyRange.upperBound..<classRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let clsRaw = String(line[classRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let cls = TriageClass(rawValue: clsRaw) {
                    self.setTriage(cls, for: key)
                    if cls == .needsReply, let msg = needModel.first(where: { ($0.messageID.isEmpty ? $0.id : $0.messageID) == key }) {
                        needsReplyMessages.append(msg)
                    }
                }
            }
            // Pre-draft replies for needs_reply items (never auto-sent!)
            if Self.preDraftEnabled && !Self.isThrottledForPower {
                for msg in needsReplyMessages.prefix(2) {
                    if Task.isCancelled || !AIUsageTracker.shared.canRunBackgroundCall() { break }
                    let key = msg.messageID.isEmpty ? msg.id : msg.messageID
                    if self.draftSuggestion(for: key) != nil { continue }
                    let draftPrompt = "Draft a brief, helpful reply (plain text, no subject line) to this email from \(msg.sender):\nSubject: \(msg.subject)\nExcerpt: \(String(msg.preview.prefix(600)))"
                    if let body = try? await Assistant.run(draftPrompt, engine: engine, timeout: 45, purpose: "bg_predraft", isBackground: true, tier: .large) {
                        self.saveDraftSuggestion(DraftSuggestion(
                            id: msg.id, messageID: key, subject: msg.subject, sender: msg.sender,
                            draftBody: body.trimmingCharacters(in: .whitespacesAndNewlines),
                            createdAt: Date(), outcome: .pending
                        ))
                    }
                }
            }
        }
    }

    func generateDailyBrief(needsReply: [MailMessage], waiting: [MailMessage], engine: Assistant.Engine?) async -> DailyBrief? {
        guard Self.dailyBriefEnabled else { return nil }
        if let cached = cachedDailyBrief() { return cached }
        guard AIUsageTracker.shared.canRunBackgroundCall() else { return nil }
        let nrLines = needsReply.prefix(8).map { "- \($0.sender): \($0.subject)" }.joined(separator: "\n")
        let waitLines = waiting.prefix(6).map { "- \($0.toAddresses ?? $0.sender): \($0.subject)" }.joined(separator: "\n")
        let prompt = """
        Write a crisp 3-5 bullet daily mail brief covering: (1) what needs a reply, (2) what's waiting on others, (3) any deadlines mentioned.
        Needs reply:
        \(nrLines.isEmpty ? "(none)" : nrLines)
        Waiting on others:
        \(waitLines.isEmpty ? "(none)" : waitLines)
        """
        guard let text = try? await Assistant.run(prompt, engine: engine, timeout: 40, purpose: "daily_brief", isBackground: true, tier: .small) else { return nil }
        let brief = DailyBrief(
            dayKey: AIUsageTracker.dayKey(),
            generatedAt: Date(),
            summary: text.trimmingCharacters(in: .whitespacesAndNewlines),
            needsReplyCount: needsReply.count,
            waitingCount: waiting.count,
            deadlineNotes: []
        )
        saveDailyBrief(brief)
        return brief
    }

    private var loadFailed = false

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode(ProactiveStoreState.self, from: data)
            lock.lock(); state = decoded; lock.unlock()
        } catch {
            lock.lock(); loadFailed = true; lock.unlock()
        }
    }

    private func persist(_ snapshot: ProactiveStoreState) {
        lock.lock()
        let blocked = loadFailed
        lock.unlock()
        guard !blocked else { return }
        queue.async { [fileURL] in
            if let data = try? JSONEncoder().encode(snapshot) {
                try? PrivateFileStore.writeAtomically(data, to: fileURL)
            }
        }
    }

    static func selfTest() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-proactive-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let engine = ProactiveInboxEngine(fileURL: tmp)
        engine.setTriage(.needsReply, for: "<m1>")
        guard engine.triage(for: "<m1>") == .needsReply else { throw MailError("Triage persistence failed") }
        let draft = DraftSuggestion(id: "1", messageID: "<m1>", subject: "Q3 review", sender: "Maya", draftBody: "Sounds good!", createdAt: Date(), outcome: .pending)
        engine.saveDraftSuggestion(draft)
        guard engine.draftSuggestion(for: "<m1>")?.draftBody == "Sounds good!" else { throw MailError("Draft suggestion failed") }
        engine.recordDraftOutcome(messageID: "<m1>", outcome: .sentEdited)
        guard engine.draftQualityStats()["sentEdited"] == 1 else { throw MailError("Draft outcome tracking failed") }
        let sent = MailMessage(accountID: UUID(), uid: 9, mailbox: "Sent", role: .sent, fromName: "Me", fromAddr: "me@example.com", subject: "Report", date: Date(), isRead: true, messageID: "<s9>", preview: "I'll send the updated deck tomorrow.", toAddresses: "alex@example.com")
        engine.scanSentCommitments([sent])
        guard engine.pendingCommitments().count == 1 else { throw MailError("Commitment extraction failed") }
        engine.saveDailyBrief(DailyBrief(dayKey: AIUsageTracker.dayKey(), generatedAt: Date(), summary: "2 items need reply", needsReplyCount: 2, waitingCount: 1, deadlineNotes: []))
        guard engine.cachedDailyBrief()?.needsReplyCount == 2 else { throw MailError("Daily brief caching failed") }
        print("Phase 3 ProactiveInboxEngine OK")
    }
}
