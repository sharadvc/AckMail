import Foundation

/// An escalation is sticky for the remainder of the turn. Native tool gates
/// remain authoritative regardless of which model planned a call.
struct AssistantRoundRouting {
    let enabled: Bool
    private var readOnly = true
    private var escalated = false
    init(enabled: Bool) { self.enabled = enabled }
    var useSmall: Bool { enabled && readOnly && !escalated }
    mutating func observe(readOnly: Bool) { self.readOnly = readOnly }
    mutating func escalate() { escalated = true }
}
