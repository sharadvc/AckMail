import Foundation

struct AssistantCommand: Identifiable {
    var id: String { name }
    let name: String
    let tool: String
    let summary: String
    var requiresApproval: Bool { AssistantCapabilities.critical.contains(tool) || tool == "prepare_schedule" }
    static let aliases: [String: String] = [
        "review": "review_mail", "search": "search_messages", "read": "read_message", "compose": "compose_draft",
        "reply": "draft_reply", "send": "send_email", "schedule": "prepare_schedule", "scheduled": "list_scheduled",
        "reminders": "list_follow_up_reminders", "snooze": "snooze_message", "wake": "wake_message",
        "labels": "list_labels", "label": "set_message_labels", "important": "set_importance",
        "category": "set_category", "forward": "forward_message", "calendar": "list_calendar_events",
        "rsvp": "respond_to_invitation", "sync": "sync_mail", "status": "get_sync_status", "activity": "list_mail_activity",
        "drafts": "list_drafts", "unsubscribe": "unsubscribe_subscriptions", "move": "prepare_move_plan",
        "cancel": "cancel_scheduled", "reschedule": "reschedule_mail", "open": "navigate",
        "thread": "read_thread", "contacts": "lookup_contact", "rules": "list_user_rules",
        "rule": "create_user_rule", "event": "create_calendar_event", "freebusy": "check_free_busy"
    ]
    static let catalog: [AssistantCommand] = {
        let common = aliases.map { AssistantCommand(name: $0.key, tool: $0.value, summary: $0.value.replacingOccurrences(of: "_", with: " ").capitalized) }
        let native = AssistantCapabilities.all.filter { aliases[$0] == nil }.map {
            AssistantCommand(name: $0, tool: $0, summary: $0.replacingOccurrences(of: "_", with: " ").capitalized)
        }
        return ([AssistantCommand(name: "help", tool: "help", summary: "Browse every AckAI command")] + common.sorted { $0.name < $1.name } + native.sorted { $0.name < $1.name })
    }()
    static func matches(_ input: String) -> [AssistantCommand] {
        guard input.hasPrefix("/"), !input.contains(where: \.isWhitespace) else { return [] }
        let query = String(input.dropFirst()).lowercased()
        return catalog.filter { query.isEmpty || $0.name.contains(query) || $0.summary.lowercased().contains(query) }
    }
    static func resolve(_ input: String) -> (command: AssistantCommand, details: String)? {
        guard input.hasPrefix("/") else { return nil }
        let parts = input.dropFirst().split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard let first = parts.first, let command = catalog.first(where: { $0.name == first.lowercased() }) else { return nil }
        return (command, parts.count > 1 ? String(parts[1]) : "")
    }
    static func prompt(_ command: AssistantCommand, details: String) -> String {
        if command.tool == "review_mail", details.isEmpty { return "Review my mail for today, read the relevant messages, and give a cited action plan. Check scheduled sends and follow-ups too. Do not change or send anything." }
        return "Use AckMail's \(command.tool) tool for this request: \(details.isEmpty ? command.summary : details). Resolve message, event or queue IDs with the appropriate scoped listing/search first. Ask only for genuinely missing or ambiguous details. Do not invent recipients, message content or scope. All critical changes require native approval; scheduling uses its editable review. If a requested action cannot be completed, explain the actual tool result."
    }
    static var help: String {
        "Type / to browse commands. Add your request after a command, for example /search invoices from last week or /schedule email Alex tomorrow at 9.\n\n" + catalog.filter { $0.name != "help" }.map { "/\($0.name) — \($0.summary)\($0.requiresApproval ? " · approval required" : "")" }.joined(separator: "\n")
    }
}
