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
        print("First-token timing and atomic turn-budget boundaries passed")
    }
}
