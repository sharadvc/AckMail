import Foundation

/// Records the first streamed token atomically; a completed call is a separate metric.
final class AssistantFirstTokenClock: @unchecked Sendable {
    private let lock = NSLock()
    private var first: Double?
    func record(milliseconds: Double) {
        lock.lock(); defer { lock.unlock() }
        if first == nil, milliseconds.isFinite, milliseconds >= 0 { first = milliseconds }
    }
    var firstMilliseconds: Double? {
        lock.lock(); defer { lock.unlock() }
        return first
    }
}

/// Cooperative turn limits. Reservations fail without consuming capacity.
struct AssistantTurnBudget {
    let start: TimeInterval
    let seconds: TimeInterval
    let calls: Int
    let bytes: Int
    private var used = 0
    init(start: TimeInterval, seconds: TimeInterval, calls: Int, bytes: Int) {
        self.start = start; self.seconds = seconds; self.calls = calls; self.bytes = bytes
    }
    mutating func reserve(calls requested: Int, bytes context: Int, now: TimeInterval) -> Bool {
        guard now.isFinite, now >= start, now - start < seconds,
              requested >= 0, requested <= calls - used,
              context >= 0, context <= bytes else { return false }
        used += requested
        return true
    }
}

/// Per-turn monotonic intervals. Durations are unions, so parallel tools and
/// nested retrievals never inflate wall time. No message content is retained.
final class AssistantTurnTrace: @unchecked Sendable {
    enum Kind: String, Codable, CaseIterable { case model, retrievalIO, tool, approval }
    struct Span: Codable { let kind: Kind; let start: Double; let end: Double }
    struct Report: Codable {
        let totalMs: Double
        let agentMs: Double
        let durationsMs: [String: Double]
        let spans: [Span]
    }
    private let lock = NSLock()
    private let start: Double
    private var spans: [Span] = []
    init(now: Double = ProcessInfo.processInfo.systemUptime) { start = now }
    func begin() -> Double { ProcessInfo.processInfo.systemUptime }
    func end(_ kind: Kind, since: Double, now: Double = ProcessInfo.processInfo.systemUptime) {
        guard since.isFinite, now.isFinite, now >= since else { return }
        lock.lock(); defer { lock.unlock() }
        spans.append(Span(kind: kind, start: max(0, since - start), end: max(0, now - start)))
    }
    func report(now: Double = ProcessInfo.processInfo.systemUptime) -> Report {
        lock.lock(); let captured = spans; lock.unlock()
        let total = max(0, now - start)
        var durations: [String: Double] = [:]
        for kind in Kind.allCases {
            let sorted = captured.filter { $0.kind == kind }.sorted { $0.start < $1.start }
            var end = 0.0; var union = 0.0
            for span in sorted {
                let upper = min(total, span.end)
                union += max(0, upper - max(end, span.start))
                end = max(end, upper)
            }
            durations[kind.rawValue] = union * 1000
        }
        return Report(totalMs: total * 1000, agentMs: max(0, total * 1000 - (durations[Kind.approval.rawValue] ?? 0)), durationsMs: durations, spans: captured)
    }
}

enum AssistantTurnInstrumentation {
    @TaskLocal static var current: AssistantTurnTrace?
}

/// Debug fixture-only observation of exactly what a provider request contains.
/// Never persists content; the benchmark immediately turns it into hashes.
final class AssistantFixtureRequestEvidence: @unchecked Sendable {
    private let lock = NSLock()
    private var payloads: [String] = []
    func capture(_ value: String) { lock.lock(); defer { lock.unlock() }; payloads.append(value) }
    func take() -> [String] { lock.lock(); defer { lock.unlock() }; let value = payloads; payloads = []; return value }
}
