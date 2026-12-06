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
