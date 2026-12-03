import Foundation

@main
enum OAuthRefreshDriver {
    enum FixtureError: Error { case requestFailed }

    static func main() throws {
        let gate = OAuthRefreshGate()
        let slow = UUID()
        let fast = UUID()
        let slowStarted = DispatchSemaphore(value: 0)
        let releaseSlow = DispatchSemaphore(value: 0)
        let fastFinished = DispatchSemaphore(value: 0)
        let work = DispatchGroup()
        work.enter()
        DispatchQueue.global().async {
            defer { work.leave() }
            _ = try! gate.run(account: slow) {
                slowStarted.signal()
                releaseSlow.wait()
                return "slow"
            }
        }
        precondition(slowStarted.wait(timeout: .now() + 2) == .success)
        work.enter()
        DispatchQueue.global().async {
            defer { work.leave() }
            let result = try! gate.run(account: fast) { "fast" }
            precondition(result == "fast")
            fastFinished.signal()
        }
        let ranIndependently = fastFinished.wait(timeout: .now() + 2) == .success
        releaseSlow.signal()
        precondition(work.wait(timeout: .now() + 2) == .success)
        guard ranIndependently else {
            FileHandle.standardError.write(Data("Fast account blocked behind slow refresh.\n".utf8))
            exit(1)
        }
        do {
            _ = try gate.run(account: slow) { throw FixtureError.requestFailed }
            preconditionFailure("Refresh unexpectedly succeeded")
        } catch FixtureError.requestFailed {}
        let retried = try gate.run(account: slow) { "retried" }
        precondition(retried == "retried")
        print("OAuth refresh independence passed.")
    }
}
