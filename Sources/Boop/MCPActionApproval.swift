import Foundation

struct MCPActionDescription: Equatable {
    let kind: String
    let accountID: String
    let messageID: String
    let detail: String
}

/// A native decision authorizes one exact action for a bounded time.
@MainActor final class MCPActionApproval {
    private let action: MCPActionDescription
    private let issuedAt: TimeInterval
    private var consumed = false

    private init(_ action: MCPActionDescription, issuedAt: TimeInterval) {
        self.action = action
        self.issuedAt = issuedAt
    }

    static func request(_ action: MCPActionDescription, now: TimeInterval,
                        present: @MainActor (MCPActionDescription) -> Bool) -> MCPActionApproval? {
        guard now.isFinite, present(action) else { return nil }
        return MCPActionApproval(action, issuedAt: now)
    }

    func consume(_ action: MCPActionDescription, now: TimeInterval) -> Bool {
        guard !consumed else { return false }
        consumed = true
        return now.isFinite && now >= issuedAt && now - issuedAt <= 120 && self.action == action
    }
}
