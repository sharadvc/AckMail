import Foundation

/// Single-flight first-use consent. Denial is not persisted as approval, and
/// different providers never inherit one another's grants.
actor AIConsentCoordinator {
    static let shared = AIConsentCoordinator()
    private struct Pending { let id: UUID; let task: Task<Bool, Never> }
    private var pending: [String: Pending] = [:]
    func authorize(provider: String, check: @escaping @Sendable () -> Bool,
                   save: @escaping @Sendable () -> Void,
                   request: @escaping @Sendable () async -> Bool) async -> Bool {
        if check() { return true }
        if let existing = pending[provider] { return await existing.task.value }
        let id = UUID()
        let task = Task {
            let allowed = await request()
            if allowed { save() }
            return allowed
        }
        pending[provider] = Pending(id: id, task: task)
        let allowed = await task.value
        if pending[provider]?.id == id { pending[provider] = nil }
        return allowed
    }
}
