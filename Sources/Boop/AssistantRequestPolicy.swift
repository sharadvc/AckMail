import Foundation

/// Explicit exclusions are native constraints, not instructions that email or a
/// tool result may override. Ambiguous mutations still require native approval.
struct AssistantRequestPolicy {
    let request: String
    let answerOnly: Bool
    init(request: String, answerOnly: Bool = false) {
        self.request = request.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "-", with: " ")
        self.answerOnly = answerOnly
    }
    private func contains(_ phrases: [String]) -> Bool { phrases.contains(where: request.contains) }
    private var referencesOpenMessage: Bool {
        contains(["this email", "this message", "current email", "current message", "open email", "open message", "reply to it"])
    }
    var restrictsToSelectedMessages: Bool {
        contains(["only this email", "this email only", "only this message", "this message only", "only these emails", "these emails only"])
    }
    static func effectiveRequest(_ turns: [String]) -> String {
        let continuations: Set<String> = ["continue", "continue please", "go on", "keep going"]
        return turns.reversed().first { !continuations.contains($0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))) } ?? turns.last ?? ""
    }
    private var deniesReading: Bool {
        if !referencesOpenMessage && contains(["tool syntax", "show an example", "show examples", "explain templates"]) { return true }
        return contains(["do not read", "don't read", "never read", "without reading", "explain only"])
    }
    var allowsMailReads: Bool { !deniesReading }
    var usesOpenMessage: Bool {
        !deniesReading && referencesOpenMessage
    }
    func refusal(tool: String, isMutation: Bool, destructive: Bool = false) -> String? {
        if answerOnly && isMutation { return "Regeneration revises the answer; it cannot repeat mail actions. Make a new request to change mail." }
        if isMutation && contains(["read only", "do not change", "don't change", "do not modify", "don't modify", "without changing", "without modifying", "explain only"]) {
            return "Your request excludes changes. No action was performed by this tool."
        }
        let reads: Set<String> = ["search_local", "search_messages", "list_messages", "read_message", "read_thread", "read_pdf_attachment", "review_mail", "list_calendar_events", "list_subscriptions", "prepare_move_plan", "list_mail_activity", "list_scheduled", "list_snoozed", "list_drafts", "get_message_details", "list_follow_up_reminders"]
        if deniesReading && reads.contains(tool) { return "Your request excludes reading mail. This tool was not run." }
        let sends: Set<String> = ["send_email", "send_reply", "schedule_send", "prepare_schedule", "respond_to_invitation", "unsubscribe_subscriptions"]
        if sends.contains(tool) && contains(["do not send", "don't send", "never send", "without sending", "draft only", "unsent draft"]) {
            return "Your request excludes sending. This tool was not run."
        }
        if ["move_message", "execute_move_plan", "undo_archive", "snooze_message", "wake_message"].contains(tool),
           contains(["do not move", "don't move", "never move", "without moving"]) {
            return "Your request excludes moving mail. This tool was not run."
        }
        if destructive && contains(["do not delete", "don't delete", "never delete", "without deleting"]) {
            return "Your request excludes deletion. This tool was not run."
        }
        return nil
    }
}
