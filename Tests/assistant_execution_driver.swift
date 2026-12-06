import Foundation

@main struct ExecutionTests {
    static func main() {
        let clock = AssistantFirstTokenClock()
        precondition(clock.firstMilliseconds == nil)
        clock.record(milliseconds: 12)
        clock.record(milliseconds: 90)
        precondition(clock.firstMilliseconds == 12, "First-token metric was overwritten")
        var budget = AssistantTurnBudget(start: 100, seconds: 300, calls: 24, bytes: 128_000)
        precondition(budget.reserve(calls: 24, bytes: 128_000, now: 101))
        precondition(!budget.reserve(calls: 1, bytes: 0, now: 102))
        var expired = AssistantTurnBudget(start: 100, seconds: 300, calls: 24, bytes: 128_000)
        precondition(!expired.reserve(calls: 1, bytes: 0, now: 400))
        precondition(!expired.reserve(calls: -1, bytes: 0, now: 101))
        precondition(!expired.reserve(calls: 1, bytes: 128_001, now: 101))
        precondition(expired.reserve(calls: 24, bytes: 1, now: 102), "Refused reservation consumed budget")
        let trace = AssistantTurnTrace(now: 100)
        trace.end(.approval, since: 101, now: 103)
        trace.end(.tool, since: 103, now: 106)
        trace.end(.tool, since: 104, now: 107)
        trace.end(.retrievalIO, since: 104, now: 106)
        let report = trace.report(now: 110)
        precondition(report.totalMs == 10_000 && report.agentMs == 8_000)
        precondition(report.durationsMs["tool"] == 4_000, "Parallel spans were double-counted")
        precondition(report.durationsMs["retrievalIO"] == 2_000)
        print("First-token timing and atomic turn-budget boundaries passed")
    }
}
