import Foundation
final class State: @unchecked Sendable {
    private let lock = NSLock()
    private var saved = false
    private var count = 0
    func hasConsent() -> Bool { lock.lock(); defer { lock.unlock() }; return saved }
    func save() { lock.lock(); saved = true; lock.unlock() }
    func revoke() { lock.lock(); saved = false; lock.unlock() }
    func prompted() { lock.lock(); count += 1; lock.unlock() }
    var prompts: Int { lock.lock(); defer { lock.unlock() }; return count }
}
@main struct Main {
    static func main() async {
        let gate = AIConsentCoordinator()
        let state = State()
        let request: @Sendable () async -> Bool = { state.prompted(); try? await Task.sleep(nanoseconds: 20_000_000); return true }
        async let a = gate.authorize(provider: "fixture", check: {state.hasConsent()}, save: {state.save()}, request: request)
        async let b = gate.authorize(provider: "fixture", check: {state.hasConsent()}, save: {state.save()}, request: request)
        let granted = await (a,b)
        precondition(granted.0 && granted.1 && state.prompts == 1)
        state.revoke()
        let denied = await gate.authorize(provider: "fixture", check: {state.hasConsent()}, save: {state.save()}, request: {state.prompted(); return false})
        precondition(!denied && !state.hasConsent() && state.prompts == 2)
        let other = State()
        let otherGranted = await gate.authorize(provider: "other", check: {other.hasConsent()}, save: {other.save()}, request: {true})
        precondition(otherGranted && !state.hasConsent())
        print("Consent single-flight, denial, revocation and provider isolation passed")
    }
}
