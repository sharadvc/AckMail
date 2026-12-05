import Foundation

/// Bounded exponential retry; a unit interval makes jitter deterministic in tests.
enum IdleRetryPolicy {
    static func delay(failures: Int, unit: Double = Double.random(in: 0...1)) -> TimeInterval {
        guard failures > 0 else { return 0 }
        let base = min(60.0, 2.0 * pow(2, Double(min(failures - 1, 5))))
        let jitter = 0.8 + 0.4 * max(0, min(1, unit))
        return min(60, base * jitter)
    }
}
