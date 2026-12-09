import Foundation

enum AutonomyMode: String, CaseIterable, Codable, Identifiable {
    case suggestOnly = "suggest_only"
    case autoWithUndo = "auto_with_undo"
    case askForEverything = "ask_for_everything"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .suggestOnly: return "Suggest only"
        case .autoWithUndo: return "Auto with undo (Default)"
        case .askForEverything: return "Ask for everything"
        }
    }
}

enum ActionExecutionPolicy: Equatable {
    case readOnly
    case autoWithUndo
    case confirm
    case denied
}

/// Enforces strict autonomy tiers. Destructive and outward-facing actions ALWAYS require native confirmation.
enum AutonomyPolicy {
    static var currentMode: AutonomyMode {
        get {
            let raw = UserDefaults.standard.string(forKey: "ackmail.autonomyMode") ?? AutonomyMode.autoWithUndo.rawValue
            return AutonomyMode(rawValue: raw) ?? .autoWithUndo
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ackmail.autonomyMode") }
    }

    /// Actions that ALWAYS require native single-use approval bound to exact args, regardless of AutonomyMode.
    static let alwaysConfirmTools: Set<String> = [
        "send_email", "send_reply", "forward_message", "execute_move_plan",
        "unsubscribe_subscriptions", "respond_to_invitation",
        "schedule_send", "cancel_scheduled", "reschedule_mail",
        "draft_reply", "compose_draft", "save_reply_draft", "create_calendar_event"
    ]

    /// Low-risk reversible actions eligible for AUTO_WITH_UNDO when AutonomyMode == .autoWithUndo.
    static let autoWithUndoTools: Set<String> = [
        "mark_read", "set_message_labels", "set_category", "set_importance",
        "snooze_message", "wake_message", "set_follow_up_reminder", "remove_follow_up_reminder"
    ]

    static func policy(for tool: String, args: [String: Any], mode: AutonomyMode = currentMode) -> ActionExecutionPolicy {
        guard AssistantCapabilities.all.contains(tool) else { return .denied }
        if AssistantCapabilities.readOnly.contains(tool) { return .readOnly }
        if alwaysConfirmTools.contains(tool) { return .confirm }

        // move_message is split by destination: archive is reversible (AUTO_WITH_UNDO), trash/junk ALWAYS confirm!
        if tool == "move_message" {
            let dest = (args["to"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard dest == "archive" else { return .confirm }
            return mode == .autoWithUndo ? .autoWithUndo : .confirm
        }

        if autoWithUndoTools.contains(tool) {
            return mode == .autoWithUndo ? .autoWithUndo : .confirm
        }
        return .confirm
    }
}

// MARK: - Activity Feed & Undo Log

struct AIActivityEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let tool: String
    let summary: String
    let messageID: String?
    let previousState: [String: String]
    var undone: Bool
}

final class AIActivityFeed {
    static let shared = AIActivityFeed()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.sharad.boop.activity-feed", qos: .utility)
    private let fileURL: URL
    private var entries: [AIActivityEntry] = []

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop")
            try? PrivateFileStore.secureDirectory(dir)
            self.fileURL = dir.appendingPathComponent("ai-activity-feed.json")
        }
        load()
    }

    func record(tool: String, summary: String, messageID: String?, previousState: [String: String] = [:]) -> AIActivityEntry {
        let entry = AIActivityEntry(id: UUID(), timestamp: Date(), tool: tool, summary: summary, messageID: messageID, previousState: previousState, undone: false)
        lock.lock()
        entries.insert(entry, at: 0)
        if entries.count > 250 { entries = Array(entries.prefix(250)) }
        let snap = entries
        lock.unlock()
        persist(snap)
        return entry
    }

    func markUndone(_ id: UUID) {
        lock.lock()
        if let idx = entries.firstIndex(where: { $0.id == id }) {
            entries[idx].undone = true
        }
        let snap = entries
        lock.unlock()
        persist(snap)
    }

    func recent(limit: Int = 50) -> [AIActivityEntry] {
        lock.lock(); defer { lock.unlock() }
        return Array(entries.prefix(limit))
    }

    private var loadFailed = false

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([AIActivityEntry].self, from: data)
            lock.lock(); entries = decoded; lock.unlock()
        } catch {
            lock.lock(); loadFailed = true; lock.unlock()
        }
    }

    private func persist(_ snapshot: [AIActivityEntry]) {
        lock.lock()
        let blocked = loadFailed
        lock.unlock()
        guard !blocked else { return }
        queue.async { [fileURL] in
            if let data = try? JSONEncoder().encode(snapshot) {
                try? PrivateFileStore.writeAtomically(data, to: fileURL)
            }
        }
    }
}

// MARK: - User Rules (strictly AUTO_WITH_UNDO actions only)

enum UserRuleAction: String, Codable, CaseIterable, Identifiable {
    case archive
    case markRead = "mark_read"
    case addLabel = "add_label"
    case snoozeMondayMorning = "snooze_monday_9am"
    case setCategory = "set_category"
    case setImportance = "set_importance"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .archive: return "Auto-archive"
        case .markRead: return "Mark as read"
        case .addLabel: return "Add label"
        case .snoozeMondayMorning: return "Snooze to Monday 9am"
        case .setCategory: return "Set category"
        case .setImportance: return "Set importance"
        }
    }
}

struct UserMailRule: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var enabled: Bool
    var fromContains: String?
    var subjectContains: String?
    var smartLabel: SmartLabel?
    var action: UserRuleAction
    var actionValue: String? // e.g. label name or category
    let createdAt: Date

    func matches(_ message: MailMessage) -> Bool {
        guard enabled else { return false }
        var hasCondition = false
        if let f = fromContains?.trimmingCharacters(in: .whitespacesAndNewlines), !f.isEmpty {
            hasCondition = true
            let haystack = "\(message.sender) \(message.fromAddr)".lowercased()
            if !haystack.contains(f.lowercased()) { return false }
        }
        if let s = subjectContains?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            hasCondition = true
            if !message.subject.lowercased().contains(s.lowercased()) { return false }
        }
        if let sl = smartLabel {
            hasCondition = true
            if !MailClassification.smartLabels(for: message).contains(sl) { return false }
        }
        return hasCondition
    }
}

final class UserRulesStore {
    static let shared = UserRulesStore()
    private let lock = NSLock()
    private let fileURL: URL
    private var rules: [UserMailRule] = []
    private var failure: StorageFailure?
    private var loadFailed = false

    var lastFailure: StorageFailure? {
        lock.lock(); defer { lock.unlock() }
        return failure
    }
    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop/user-rules.json")
        guard FileManager.default.fileExists(atPath: self.fileURL.path) else { return }
        do { rules = try JSONDecoder().decode([UserMailRule].self, from: Data(contentsOf: self.fileURL)) }
        catch {
            let failure = StorageFailure(.assistantRules, error: error)
            self.failure = failure; loadFailed = true
            StorageDiagnostics.record(failure)
        }
    }
    func all() -> [UserMailRule] {
        lock.lock(); defer { lock.unlock() }
        return rules
    }
    /// Publish only after the atomic file write and directory sync succeed.
    private func commit(_ update: (inout [UserMailRule]) -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        if loadFailed { throw failure ?? StorageFailure(.assistantRules, code: -1) }
        var next = rules
        update(&next)
        do {
            try PrivateFileStore.writeAtomically(JSONEncoder().encode(next), to: fileURL)
            rules = next; failure = nil
        } catch {
            let failure = StorageFailure(.assistantRules, error: error)
            self.failure = failure
            StorageDiagnostics.record(failure)
            throw failure
        }
    }
    @discardableResult
    func add(_ rule: UserMailRule) throws -> UserMailRule {
        try commit { $0.insert(rule, at: 0) }
        return rule
    }
    func setEnabled(_ enabled: Bool, id: UUID) throws {
        try commit { rules in if let index = rules.firstIndex(where: { $0.id == id }) { rules[index].enabled = enabled } }
    }
    func delete(id: UUID) throws {
        try commit { $0.removeAll { $0.id == id } }
    }
    func matchingRules(for message: MailMessage) -> [UserMailRule] {
        all().filter { $0.matches(message) }
    }
}

enum AutonomyEngineTests {
    static func selfTest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-autonomy-\(UUID().uuidString)")
        try PrivateFileStore.secureDirectory(root)
        defer { try? FileManager.default.removeItem(at: root) }

        // 1. Destructive/outward actions MUST ALWAYS require confirmation even in autoWithUndo mode
        for tool in ["send_email", "send_reply", "forward_message", "execute_move_plan", "unsubscribe_subscriptions", "respond_to_invitation", "schedule_send", "cancel_scheduled"] {
            guard AutonomyPolicy.policy(for: tool, args: [:], mode: .autoWithUndo) == .confirm else {
                throw MailError("Safety violation: \(tool) must require confirm!")
            }
        }
        guard AutonomyPolicy.policy(for: "move_message", args: ["to": "trash"], mode: .autoWithUndo) == .confirm,
              AutonomyPolicy.policy(for: "move_message", args: ["to": "junk"], mode: .autoWithUndo) == .confirm,
              AutonomyPolicy.policy(for: "move_message", args: ["to": "archive"], mode: .autoWithUndo) == .autoWithUndo,
              AutonomyPolicy.policy(for: "move_message", args: ["to": "archive"], mode: .askForEverything) == .confirm,
              AutonomyPolicy.policy(for: "mark_read", args: [:], mode: .autoWithUndo) == .autoWithUndo,
              AutonomyPolicy.policy(for: "unknown_evil_tool", args: [:], mode: .autoWithUndo) == .denied else {
            throw MailError("AutonomyPolicy tier check failed")
        }

        // 2. Activity feed + undo
        let feedURL = root.appendingPathComponent("feed.json")
        defer { try? FileManager.default.removeItem(at: feedURL) }
        let feed = AIActivityFeed(fileURL: feedURL)
        let entry = feed.record(tool: "mark_read", summary: "Marked read", messageID: "m1", previousState: ["isRead": "false"])
        feed.markUndone(entry.id)
        guard feed.recent().first?.undone == true else { throw MailError("Activity feed undo failed") }

        // 3. User rules
        let rulesURL = root.appendingPathComponent("rules.json")
        defer { try? FileManager.default.removeItem(at: rulesURL) }
        let store = UserRulesStore(fileURL: rulesURL)
        let rule = UserMailRule(id: UUID(), name: "Archive receipts", enabled: true, fromContains: "stripe", subjectContains: "receipt", smartLabel: nil, action: .archive, actionValue: nil, createdAt: Date())
        try store.add(rule)
        let msg = MailMessage(accountID: UUID(), uid: 1, mailbox: "INBOX", role: .inbox, fromName: "Stripe", fromAddr: "billing@stripe.com", subject: "Your receipt", date: Date(), isRead: false, messageID: "<r1>", preview: "")
        guard store.matchingRules(for: msg).count == 1 else { throw MailError("User rule matching failed") }
        try store.setEnabled(false, id: rule.id)
        guard store.matchingRules(for: msg).isEmpty else { throw MailError("Disabled rule still matched") }
        print("Phase 4 AutonomyPolicy, AIActivityFeed & UserRulesStore OK")
    }
}
