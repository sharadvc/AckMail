import Foundation
import OSLog

/// Prompt byte breakdown by section for per-turn observability.
struct PromptSectionBreakdown: Codable, Equatable {
    var systemBytes: Int = 0
    var toolGuideBytes: Int = 0
    var accountsBytes: Int = 0
    var openMessageBytes: Int = 0
    var retrievedBytes: Int = 0
    var instructionsBytes: Int = 0
    var transcriptBytes: Int = 0

    var totalBytes: Int {
        systemBytes + toolGuideBytes + accountsBytes + openMessageBytes + retrievedBytes + instructionsBytes + transcriptBytes
    }
    var estimatedTokens: Int { max(1, totalBytes / 4) }
}

/// One recorded AI model call.
struct AICallRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let engine: String
    let model: String
    let purpose: String
    let isBackground: Bool
    let ttftMs: Double?
    let totalMs: Double
    let tokensIn: Int
    let tokensOut: Int
    let toolCalls: Int
    let estimatedCostUSD: Double
    let promptBreakdown: PromptSectionBreakdown?
    let succeeded: Bool
    let error: String?
    #if DEBUG
    var reportedUsage: CodexBenchmarkUsage.Tokens? = nil
    #endif
}

/// Daily aggregated totals per engine.
struct EngineDailyUsage: Codable, Equatable {
    var calls: Int = 0
    var backgroundCalls: Int = 0
    var tokensIn: Int = 0
    var tokensOut: Int = 0
    var estimatedCostUSD: Double = 0
}

struct DailyUsageBucket: Codable, Equatable {
    var dayKey: String
    var byEngine: [String: EngineDailyUsage] = [:]

    var totalCalls: Int { byEngine.values.reduce(0) { $0 + $1.calls } }
    var totalBackgroundCalls: Int { byEngine.values.reduce(0) { $0 + $1.backgroundCalls } }
    var totalTokensIn: Int { byEngine.values.reduce(0) { $0 + $1.tokensIn } }
    var totalTokensOut: Int { byEngine.values.reduce(0) { $0 + $1.tokensOut } }
    var totalCostUSD: Double { byEngine.values.reduce(0) { $0 + $1.estimatedCostUSD } }
}

enum BudgetStatus: Equatable {
    case ok(spentUSD: Double, capUSD: Double)
    case warning80(spentUSD: Double, capUSD: Double)
    case exceeded(spentUSD: Double, capUSD: Double)
}

/// Central tracker used by every model call in AckMail. Thread-safe and persisted daily.
final class AIUsageTracker {
    static let shared = AIUsageTracker()
    private let lock = NSLock()
    private var buckets: [String: DailyUsageBucket] = [:]
    private var recentCalls: [AICallRecord] = []
    private let maxRecent = 200
    private let persistQueue = DispatchQueue(label: "com.sharad.boop.ai-usage", qos: .utility)
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop")
            try? PrivateFileStore.secureDirectory(dir)
            self.fileURL = dir.appendingPathComponent("ai-usage-daily.json")
        }
        load()
    }

    static func dayKey(for date: Date = Date()) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    static func estimateTokens(_ text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        return max(1, text.utf8.count / 4)
    }

    /// Approximate USD cost per 1M tokens (input, output) for budget tracking.
    static func estimateCostUSD(engine: String, model: String, tokensIn: Int, tokensOut: Int) -> Double {
        let e = engine.lowercased()
        let m = model.lowercased()
        if e.contains("ollama") || e.contains("local") { return 0 }
        let rates: (Double, Double)
        if m.contains("haiku") || m.contains("flash") || m.contains("mini") || m.contains("nano") {
            rates = (0.40, 1.60)
        } else if m.contains("opus") {
            rates = (15.0, 75.0)
        } else if m.contains("sonnet") || m.contains("claude") {
            rates = (3.0, 15.0)
        } else if m.contains("gemini") {
            rates = (1.25, 5.0)
        } else {
            rates = (2.50, 10.0)
        }
        return (Double(tokensIn) * rates.0 + Double(tokensOut) * rates.1) / 1_000_000.0
    }

    func record(_ call: AICallRecord) {
        let key = Self.dayKey(for: call.timestamp)
        lock.lock()
        var bucket = buckets[key] ?? DailyUsageBucket(dayKey: key)
        var eng = bucket.byEngine[call.engine] ?? EngineDailyUsage()
        eng.calls += 1
        if call.isBackground { eng.backgroundCalls += 1 }
        eng.tokensIn += call.tokensIn
        eng.tokensOut += call.tokensOut
        eng.estimatedCostUSD += call.estimatedCostUSD
        bucket.byEngine[call.engine] = eng
        buckets[key] = bucket
        // Keep last 60 days
        if buckets.count > 60 {
            for oldKey in buckets.keys.sorted().prefix(buckets.count - 60) {
                buckets.removeValue(forKey: oldKey)
            }
        }
        recentCalls.append(call)
        if recentCalls.count > maxRecent { recentCalls.removeFirst(recentCalls.count - maxRecent) }
        let snapshot = buckets
        lock.unlock()

        PerfTelemetry.shared.log(
            category: "ai_call",
            metrics: ["ttft_ms": call.ttftMs ?? .nan, "total_ms": call.totalMs, "in": Double(call.tokensIn),
                      "out": Double(call.tokensOut), "tools": Double(call.toolCalls),
                      "cost": call.estimatedCostUSD, "ok": call.succeeded ? 1 : 0]
        )

        persistQueue.async { [fileURL] in
            if let data = try? JSONEncoder().encode(snapshot) {
                try? PrivateFileStore.writeAtomically(data, to: fileURL)
            }
        }
    }

    func todayBucket(at date: Date = Date()) -> DailyUsageBucket {
        let key = Self.dayKey(for: date)
        lock.lock()
        defer { lock.unlock() }
        return buckets[key] ?? DailyUsageBucket(dayKey: key)
    }

    func allBuckets() -> [DailyUsageBucket] {
        lock.lock()
        defer { lock.unlock() }
        return buckets.values.sorted { $0.dayKey > $1.dayKey }
    }

    func flush() { persistQueue.sync {} }

    func recent(limit: Int = 50) -> [AICallRecord] {
        lock.lock()
        defer { lock.unlock() }
        return Array(recentCalls.suffix(limit).reversed())
    }

    func dailyCapUSD() -> Double {
        let stored = UserDefaults.standard.double(forKey: "ackmail.aiDailyCostCapUSD")
        return stored > 0 ? stored : 5.0
    }

    func dailyBackgroundCallCap() -> Int {
        let stored = UserDefaults.standard.integer(forKey: "ackmail.aiDailyBackgroundCap")
        return stored > 0 ? stored : 150
    }

    func checkBudget(at date: Date = Date()) -> BudgetStatus {
        let cap = dailyCapUSD()
        let spent = todayBucket(at: date).totalCostUSD
        if spent >= cap { return .exceeded(spentUSD: spent, capUSD: cap) }
        if spent >= cap * 0.8 { return .warning80(spentUSD: spent, capUSD: cap) }
        return .ok(spentUSD: spent, capUSD: cap)
    }

    func canRunBackgroundCall(at date: Date = Date()) -> Bool {
        if case .exceeded = checkBudget(at: date) { return false }
        return todayBucket(at: date).totalBackgroundCalls < dailyBackgroundCallCap()
    }

    func resetToday(at date: Date = Date()) {
        let key = Self.dayKey(for: date)
        lock.lock()
        buckets[key] = DailyUsageBucket(dayKey: key)
        let snapshot = buckets
        lock.unlock()
        persistQueue.async { [fileURL] in
            if let data = try? JSONEncoder().encode(snapshot) {
                try? PrivateFileStore.writeAtomically(data, to: fileURL)
            }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: DailyUsageBucket].self, from: data) else { return }
        lock.lock()
        buckets = decoded
        lock.unlock()
    }
}

/// Lightweight os_signpost + rolling debug log for launch, sync, search, and AI latencies.
final class PerfTelemetry: @unchecked Sendable {
    static let shared = PerfTelemetry()
    static let subsystem = "com.sharad.boop.perf"
    private let logger = Logger(subsystem: subsystem, category: "perf")
    private let signposter = OSSignposter(subsystem: subsystem, category: "perf")
    private let lock = NSLock()
    private let isoFormatter = ISO8601DateFormatter()
    private let logQueue = DispatchQueue(label: "com.sharad.boop.perf-log", qos: .utility)
    private let processStart = CFAbsoluteTimeGetCurrent()
    private var firstInboxRecorded = false
    private var metrics: [String: Double] = [:]
    private let logURL: URL
    private var hitchTimer: Timer?
    private var previousTick: TimeInterval?

    @MainActor func startHitchMonitorIfRequested() {
        guard ProcessInfo.processInfo.environment["AM_PERF"] == "1", hitchTimer == nil else { return }
        previousTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let previous = self.previousTick {
                let delay = (now - previous - 0.016) * 1000
                if delay > 16 { self.log(category: "hitch", metrics: ["runloop_delay_ms": delay]) }
            }
            self.previousTick = now
        }
        hitchTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop")
        try? PrivateFileStore.secureDirectory(dir)
        self.logURL = dir.appendingPathComponent("perf-metrics-v1.log")
    }

    func beginInterval(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name)
    }

    func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }

    func recordFirstInboxRendered(messageCount: Int) {
        lock.lock()
        guard !firstInboxRecorded else { lock.unlock(); return }
        firstInboxRecorded = true
        let ms = (CFAbsoluteTimeGetCurrent() - processStart) * 1000.0
        metrics["cold_launch_first_inbox_ms"] = ms
        lock.unlock()
        signposter.emitEvent("FirstInboxRendered")
        log(category: "launch", metrics: ["cold_launch_first_inbox_ms": ms, "messages": Double(messageCount)])
    }

    func recordNewMailLatency(ms: Double, account: String) {
        lock.lock()
        metrics["last_new_mail_latency_ms"] = ms
        lock.unlock()
        signposter.emitEvent("NewMailArrived")
        log(category: "idle", metrics: ["new_mail_latency_ms": ms])
    }

    func recordSync(ms: Double, accounts: Int) {
        lock.lock()
        metrics["last_sync_ms"] = ms
        lock.unlock()
        log(category: "sync", metrics: ["sync_ms": ms, "accounts": Double(accounts)])
    }

    func recordSearch(kind: String, ms: Double, hits: Int, queryLength: Int) {
        lock.lock()
        metrics["last_\(kind)_search_ms"] = ms
        lock.unlock()
        log(category: "search", metrics: ["ms": ms, "hits": Double(hits), "qlen": Double(queryLength)])
    }

    func snapshotMetrics() -> [String: Double] {
        lock.lock()
        defer { lock.unlock() }
        return metrics
    }

    func log(category: StaticString, metrics: [String: Double]) {
        let permitted: Set<String> = ["runloop_delay_ms", "cold_launch_first_inbox_ms", "messages",
            "new_mail_latency_ms", "sync_ms", "accounts", "ms", "hits", "qlen",
            "model_ms", "retrieval_ms", "tool_ms", "approval_ms", "agent_ms", "ttft_ms", "total_ms", "in", "out", "tools", "cost", "ok"]
        let message = metrics.keys.sorted().compactMap { key -> String? in
            guard permitted.contains(key), let value = metrics[key], value.isFinite else { return nil }
            return "\(key)=\(value)"
        }.joined(separator: " ")
        let category = String(describing: category)
        logger.debug("[\(category, privacy: .private)] \(message, privacy: .private)")
        lock.lock()
        let ts = isoFormatter.string(from: Date())
        lock.unlock()
        let line = "\(ts) [\(category)] \(message)\n"
        logQueue.async { [logURL] in
            if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
               let size = attrs[.size] as? Int, size > 2_000_000 {
                try? FileManager.default.removeItem(at: logURL)
            }
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: logURL.path),
                   let handle = try? FileHandle(forWritingTo: logURL) {
                    defer { try? handle.close() }
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                } else {
                    try? data.write(to: logURL, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: logURL.path)
                }
            }
        }
    }

    static func selfTest() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-usage-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let tracker = AIUsageTracker(fileURL: tmp)
        let call = AICallRecord(
            id: UUID(), timestamp: Date(), engine: "anthropicAPI", model: "claude-sonnet",
            purpose: "test", isBackground: true, ttftMs: 120, totalMs: 450,
            tokensIn: 1000, tokensOut: 250, toolCalls: 1,
            estimatedCostUSD: AIUsageTracker.estimateCostUSD(engine: "anthropicAPI", model: "claude-sonnet", tokensIn: 1000, tokensOut: 250),
            promptBreakdown: PromptSectionBreakdown(systemBytes: 400, toolGuideBytes: 300),
            succeeded: true, error: nil
        )
        tracker.record(call)
        let bucket = tracker.todayBucket()
        guard bucket.totalCalls == 1, bucket.totalBackgroundCalls == 1, bucket.totalTokensIn == 1000, bucket.totalTokensOut == 250, bucket.totalCostUSD > 0 else {
            throw MailError("AIUsageTracker daily bucket failed")
        }
        let budgetFile = tmp.deletingLastPathComponent().appendingPathComponent("ackmail-budget-\(UUID().uuidString).json")
        let budgetTracker = AIUsageTracker(fileURL:budgetFile)
        // The cap value is read from the current process preferences; this does
        // not change the app setting or consult the user's real usage file.
        let capped = AICallRecord(id:UUID(),timestamp:Date(),engine:"fixture",model:"fixture",purpose:"budget-test",isBackground:false,ttftMs:nil,totalMs:0,tokensIn:0,tokensOut:0,toolCalls:0,estimatedCostUSD:budgetTracker.dailyCapUSD(),promptBreakdown:nil,succeeded:true,error:nil)
        budgetTracker.record(capped)
        guard case .exceeded = budgetTracker.checkBudget() else { throw MailError("Daily cap did not stop new inference") }
        let tomorrow = Date().addingTimeInterval(86400)
        guard case .ok = budgetTracker.checkBudget(at:tomorrow) else { throw MailError("Daily budget did not roll over") }
        budgetTracker.flush()
        try? FileManager.default.removeItem(at:budgetFile)
        guard AIUsageTracker.estimateCostUSD(engine: "ollama", model: "llama3", tokensIn: 10_000, tokensOut: 5_000) == 0 else {
            throw MailError("Ollama local cost should be 0")
        }
    }
}
