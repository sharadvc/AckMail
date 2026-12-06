import Foundation

extension AppModel {
    func agentExtendedDescription(_ name: String, _ args: [String: Any]) -> String {
        let id = args["id"] as? String ?? ""
        let message = agentMessage(id)
        let context = message.map { "\($0.subject) · \($0.fromAddr)\nAccount: \(account($0.accountID)?.email ?? "removed")" } ?? id
        let fields = (try? JSONSerialization.data(withJSONObject: args, options: [.prettyPrinted, .sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "Invalid arguments"
        if ["cancel_scheduled", "reschedule_mail"].contains(name), let item = scheduled.first(where: { item in item.id.uuidString == id && agentAccountScope("").accounts.contains(where: { $0.id == item.accountID }) }) {
            return "\(name == "cancel_scheduled" ? "Cancel scheduled email" : "Change scheduled time")\nFrom: \(account(item.accountID)?.email ?? "removed")\nTo: \(item.to)\nSubject: \(item.subject)\nCurrent time: \(item.sendAt.formatted())\n\n\(fields)"
        }
        if name == "respond_to_invitation", let event = agentCalendarEvents[id], agentAccountScope("").accounts.contains(where: { $0.id == event.message.accountID }) {
            return "Send calendar RSVP: \(args["status"] as? String ?? "")\n\(event.title) · \(event.start.formatted())\nOrganizer: \(event.organizerLine ?? "unknown")\nFrom: \(account(event.message.accountID)?.email ?? "removed")"
        }
        return "Approve \(name.replacingOccurrences(of: "_", with: " "))\n\(context)\n\n\(fields)\n\nThis changes mail or saved app data. Draft actions may replace the current composer draft."
    }

    func agentRunExtended(_ name: String, _ args: [String: Any]) async -> String {
        // This helper is called only behind agentRun's central authorization gate.
        func str(_ key: String) -> String { args[key] as? String ?? "" }
        let scope = agentAccountScope(str("account"))
        if let error = scope.error { return error }
        let allowed = Set(scope.accounts.map(\.id))
        func allowedMessage() -> MailMessage? {
            guard let message = agentMessage(str("id")), allowed.contains(message.accountID) else { return nil }
            return message
        }
        let queue = scheduled.filter { allowed.contains($0.accountID) }
        let reminders = followUpReminders.filter { allowed.contains($0.message.accountID) }
        let sleepers = snoozed.values.filter { allowed.contains($0.message.accountID) }
        switch name {
        case "list_mail_activity", "list_scheduled", "list_follow_up_reminders", "list_snoozed", "list_drafts", "get_sync_status":
            var sections: [String] = []
            if ["list_mail_activity", "list_scheduled"].contains(name) {
                sections.append("Scheduled sends (\(queue.count)):\n" + queue.prefix(100).map {
                    "queue id:\($0.id.uuidString) | \(account($0.accountID)?.email ?? "removed") | to:\($0.to) | \($0.subject) | send at:\(ISO8601DateFormatter().string(from: $0.sendAt)) | \($0.lastError ?? ($0.lastTried == nil ? "queued" : "attempted; inspect before retrying"))"
                }.joined(separator: "\n"))
            }
            if ["list_mail_activity", "list_follow_up_reminders"].contains(name) {
                sections.append("Follow-up reminders (\(reminders.count)):\n" + reminders.prefix(100).map {
                    "id:\($0.id) | \($0.message.subject) | due:\($0.due.formatted()) | state:\($0.state.rawValue) | \($0.error ?? "")"
                }.joined(separator: "\n"))
            }
            if ["list_mail_activity", "list_snoozed"].contains(name) {
                sections.append("Snoozed messages (\(sleepers.count)):\n" + sleepers.prefix(100).map {
                    "id:\($0.message.id) | \($0.message.subject) | until:\($0.until.formatted())"
                }.joined(separator: "\n"))
            }
            if ["list_mail_activity", "list_drafts"].contains(name) {
                if let accountID = draft.accountID, allowed.contains(accountID), !draft.to.isEmpty || !draft.subject.isEmpty || !draft.body.isEmpty {
                    sections.append("Local unsent draft | from:\(account(accountID)?.email ?? "") | to:\(draft.to) | subject:\(draft.subject)" + (name == "list_drafts" && assistantReadsBodies ? "\nBody:\(String(draft.body.prefix(4000)))" : (name == "list_drafts" ? "\nBody hidden by privacy setting." : "\nBody omitted from generic activity listing.")))
                } else { sections.append("No local composer draft in this account scope. Use list_messages folder:drafts for provider drafts.") }
            }
            if ["list_mail_activity", "get_sync_status"].contains(name) {
                sections.append("Sync:\n" + scope.accounts.map {
                    "\($0.email) | \(errors[$0.id] ?? backfillErrors[$0.id] ?? syncProgress[$0.id] ?? "No recorded sync error") | last inbox sync:\(lastAccountSync[$0.id]?.formatted() ?? "not yet") | indexed:\(loadedCount(for: $0.id))"
                }.joined(separator: "\n"))
            }
            return sections.joined(separator: "\n\n") + "\nListings show at most 100 items per section. AckMail must be open and connected for delivery and reminder checks."
        case "get_message_details":
            guard let message = allowedMessage() else { return "No message in the selected account scope." }
            return headerLine(message) + "\nLabels: \(labels(for: message).joined(separator: ", "))\nCategory: \(category(for: message).rawValue)\nImportance: \(importanceReason(for: message) ?? "No importance signal")"
        case "list_labels":
            return "Available local labels: " + mailOrganization.labels.joined(separator: ", ") + ". Labels and category corrections are local to AckMail."
        case "sync_mail":
            for account in scope.accounts {
                if Task.isCancelled { break }
                await retrySync(for: account)
            }
            return await agentRun("get_sync_status", args)
        case "navigate":
            switch str("section") {
            case "home": show(.inbox)
            case "calendar": detail = .calendar
            case "scheduled": detail = .scheduled
            case "snoozed": detail = .snoozed
            case "follow_up_reminders": detail = .followUpReminders
            case "subscriptions": detail = .subscriptions
            default:
                guard let role = FolderRole(rawValue: str("section")) else { return "Choose inbox, drafts, sent, archive, junk, trash, calendar, scheduled, snoozed, subscriptions or follow_up_reminders." }
                show(role)
            }
            return "Opened \(str("section"))."
        case "send_email":
            guard scope.accounts.count == 1, let account = scope.accounts.first else { return "Choose one explicit sending account." }
            let request = AssistantScheduleRequest(accountID: account.id, to: str("to"), subject: str("subject"), body: str("body"), sendAt: Date().addingTimeInterval(3600), scope: AssistantAccountScope(accountID: account.id), requestedTime: true)
            if let error = request.validation(accounts: accounts) { return "Could not queue: \(error)" }
            var outgoing = Draft(); outgoing.accountID = account.id; outgoing.to = request.to; outgoing.subject = request.subject; outgoing.body = request.body
            let delay = max(1, MailDeliveryPreferences.undoSeconds)
            if let error = enqueue(outgoing, at: Date().addingTimeInterval(TimeInterval(delay))) { return "Could not queue: \(error)" }
            return "Approved email queued for delivery in \(delay) seconds. It has not yet been accepted by the provider. Use list_scheduled and cancel_scheduled to cancel while still queued."
        case "cancel_scheduled":
            guard let item = queue.first(where: { $0.id.uuidString == str("id") }) else { return "No scheduled email in the selected account scope." }
            actionError = nil; cancelScheduled(item)
            return scheduled.contains(where: { $0.id == item.id }) ? (actionError ?? "Cannot cancel: delivery may already be in progress.") : "Scheduled email cancelled. It will not be sent by this queue."
        case "reschedule_mail":
            guard let item = queue.first(where: { $0.id.uuidString == str("id") }),
                  let date = ISO8601DateFormatter().date(from: str("scheduled_at")) else { return "Choose an existing scheduled ID and a valid ISO8601 time." }
            return rescheduleAssistantMail(item, at: date)
        case "snooze_message":
            guard let message = allowedMessage(), let date = ISO8601DateFormatter().date(from: str("until")), date > Date() else { return "Choose a scoped message and future ISO8601 time." }
            actionError = nil
            snooze(message, until: date)
            return actionError ?? "Message snoozed until \(date.formatted())."
        case "wake_message":
            guard let entry = snoozed[str("id")], allowed.contains(entry.message.accountID) else { return "No snoozed message in selected scope." }
            actionError = nil
            wake(str("id")); return actionError ?? "Message returned to the inbox."
        case "remove_follow_up_reminder":
            guard reminders.contains(where: { $0.id == str("id") }) else { return "No reminder in selected scope." }
            actionError = nil; removeFollowUpReminder(str("id")); return actionError ?? "Follow-up reminder removed."
        case "set_message_labels":
            guard let message = allowedMessage(), let wanted = args["labels"] as? [String], wanted.count <= 20,
                  wanted.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 40 && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }) else { return "Choose a scoped message and up to 20 valid labels of 40 characters each." }
            actionError = nil
            replaceLabels(wanted, for: message)
            if let error = actionError { return "Could not update labels: \(error)" }
            return "Local message labels updated: \(labels(for: message).joined(separator: ", "))."
        case "set_importance":
            guard let message = allowedMessage(), ["important", "not_important", "automatic"].contains(str("value")) else { return "Choose a scoped message and important, not_important or automatic." }
            actionError = nil
            setImportance(str("value") == "automatic" ? nil : str("value") == "important", for: message)
            if let error = actionError { return "Could not update importance: \(error)" }
            return "Importance updated."
        case "set_category":
            guard let message = allowedMessage(), str("category") == "automatic" || MailCategory(rawValue: str("category")) != nil else { return "Choose a scoped message and primary, updates, promotions or automatic." }
            actionError = nil
            setCategory(MailCategory(rawValue: str("category")), for: message)
            if let error = actionError { return "Could not update category: \(error)" }
            return "Local category updated. No mail was moved to a server folder."
        case "forward_message":
            guard let message = allowedMessage(), assistantReadsBodies else { return "Choose a scoped message and allow body reading to prepare a forward." }
            do {
                let parsed = MIME.parse(try await downloadCalendarCandidate(message))
                compose(forward: message)
                draft.to = str("to")
                draft.body = str("body") + "\n\nForwarded message from \(message.fromAddr):\n" + (parsed.text ?? MIME.stripTags(parsed.html ?? ""))
                draft.attachments = parsed.attachments.map { OutgoingAttachment(name: $0.name, data: $0.data) }
                return "Forward prepared with the original message and attachments. It is unsent in the composer."
            } catch { return "Could not prepare forward: \(error.localizedDescription)" }
        case "save_reply_draft":
            guard let message = allowedMessage() else { return "Choose a scoped message." }
            do { return try await createProviderReplyDraft(message, body: str("body")) }
            catch { return "Could not save provider draft: \(error.localizedDescription)" }
        case "respond_to_invitation":
            guard let event = agentCalendarEvents[str("id")], allowed.contains(event.message.accountID) else { return "List calendar events first and choose an event ID in the selected scope." }
            let response: CalendarReplyStatus
            switch str("status") { case "accept": response = .accepted; case "decline": response = .declined; case "tentative": response = .tentative; default: return "Choose accept, decline or tentative." }
            do { try await respondToInvitation(event, status: response); return "Calendar RSVP sent to the invitation organizer." }
            catch { return "Could not confirm RSVP delivery. Check Sent before retrying: \(error.localizedDescription)" }
        default: return "Unknown tool. No action was performed."
        }
    }
}
