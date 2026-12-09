import Contacts
import Foundation

struct WritingStyleProfile: Codable, Equatable {
    var updatedAt: Date
    var sampleCount: Int
    var averageWordCount: Int
    var preferredGreeting: String
    var preferredSignOff: String
    var toneSummary: String

    var promptSnippet: String {
        guard sampleCount > 0 else { return "" }
        return "User writing style (learned from \(sampleCount) sent emails): \(toneSummary). Typical length ~\(averageWordCount) words. Common greeting: “\(preferredGreeting)”. Common sign-off: “\(preferredSignOff)”."
    }
}

struct ContactMemoryEntry: Codable, Identifiable, Equatable {
    var id: String { email }
    let email: String
    var displayName: String
    var lastTopics: [String]
    var typicalTone: String
    var interactionCount: Int
    var lastInteractionDate: Date
}

struct VoiceMemoryFile: Codable {
    var schemaVersion: Int = 1
    var style: WritingStyleProfile?
    var contacts: [String: ContactMemoryEntry] = [:]
}

/// Local-only writing-style profile and per-contact relationship memory + CNContactStore lookup.
final class VoiceAndMemoryStore {
    static let shared = VoiceAndMemoryStore()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.sharad.boop.voice-memory", qos: .utility)
    private let fileURL: URL
    private var store = VoiceMemoryFile()

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Boop")
            try? PrivateFileStore.secureDirectory(dir)
            self.fileURL = dir.appendingPathComponent("voice-memory.json")
        }
        load()
    }

    var styleProfile: WritingStyleProfile? {
        lock.lock(); defer { lock.unlock() }
        return store.style
    }

    func resetStyle() {
        lock.lock()
        store.style = nil
        let snap = store
        lock.unlock()
        persist(snap)
    }

    func contactMemory(for email: String) -> ContactMemoryEntry? {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock(); defer { lock.unlock() }
        return store.contacts[key]
    }

    func draftingContext(for recipientEmail: String?) -> String {
        var parts: [String] = []
        if let style = styleProfile, !style.promptSnippet.isEmpty {
            parts.append(style.promptSnippet)
        }
        if let recipientEmail, let mem = contactMemory(for: recipientEmail) {
            let topics = mem.lastTopics.prefix(3).joined(separator: "; ")
            parts.append("Prior history with \(mem.displayName) (\(mem.email)): \(mem.interactionCount) messages, last on \(mem.lastInteractionDate.formatted(date: .abbreviated, time: .omitted)), recent topics: \(topics).")
        }
        return parts.joined(separator: "\n")
    }

    /// Rebuilds writing style profile from sent messages (local heuristic, zero cloud calls).
    @discardableResult
    func rebuildStyle(from sentMessages: [MailMessage]) -> WritingStyleProfile {
        let samples = sentMessages.prefix(80)
        var totalWords = 0
        var greetings: [String: Int] = [:]
        var signOffs: [String: Int] = [:]
        var casualHits = 0
        var formalHits = 0

        for m in samples {
            let text = m.preview.trimmingCharacters(in: .whitespacesAndNewlines)
            let words = text.split(whereSeparator: \.isWhitespace)
            totalWords += max(8, words.count)
            let lower = text.lowercased()
            for g in ["hey ", "hi ", "hello ", "dear "] where lower.hasPrefix(g) {
                greetings[g.trimmingCharacters(in: .whitespaces).capitalized, default: 0] += 1
            }
            for s in ["thanks", "best", "cheers", "regards", "sincerely"] where lower.contains(s) {
                signOffs[s.capitalized, default: 0] += 1
            }
            if lower.contains("hey ") || lower.contains("!") || lower.contains("cheers") { casualHits += 1 }
            if lower.contains("dear ") || lower.contains("sincerely") || lower.contains("regards") { formalHits += 1 }
        }

        let count = max(1, samples.count)
        let avgWords = samples.isEmpty ? 45 : max(12, totalWords / count)
        let topGreeting = greetings.max(by: { $0.value < $1.value })?.key ?? "Hi"
        let topSignOff = signOffs.max(by: { $0.value < $1.value })?.key ?? "Best"
        let tone: String
        if formalHits > casualHits + 2 { tone = "concise and formal" }
        else if casualHits > formalHits + 2 { tone = "warm and direct" }
        else { tone = "clear, friendly, and professional" }

        let profile = WritingStyleProfile(
            updatedAt: Date(),
            sampleCount: samples.count,
            averageWordCount: avgWords,
            preferredGreeting: topGreeting,
            preferredSignOff: topSignOff,
            toneSummary: tone
        )
        lock.lock()
        store.style = profile
        let snap = store
        lock.unlock()
        persist(snap)
        return profile
    }

    /// Updates local per-contact memory off the main thread.
    func updateContactMemory(from messages: [MailMessage], ownAddresses: Set<String>) {
        var map: [String: ContactMemoryEntry] = [:]
        for m in messages.prefix(1500) {
            let fromLower = m.fromAddr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let targetEmail: String
            let targetName: String
            if ownAddresses.contains(fromLower) {
                guard let toFirst = MIME.emailAddresses(m.toAddresses ?? "").first?.lowercased(), !ownAddresses.contains(toFirst) else { continue }
                targetEmail = toFirst
                targetName = toFirst
            } else {
                guard !MailClassification.isAutomated(m), !fromLower.isEmpty else { continue }
                targetEmail = fromLower
                targetName = m.sender.isEmpty ? fromLower : m.sender
            }
            let subj = m.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let dt = m.date ?? .distantPast
            if var existing = map[targetEmail] {
                existing.interactionCount += 1
                if dt > existing.lastInteractionDate { existing.lastInteractionDate = dt }
                if !subj.isEmpty, !existing.lastTopics.contains(subj), existing.lastTopics.count < 5 {
                    existing.lastTopics.append(subj)
                }
                map[targetEmail] = existing
            } else {
                map[targetEmail] = ContactMemoryEntry(
                    email: targetEmail,
                    displayName: targetName,
                    lastTopics: subj.isEmpty ? [] : [subj],
                    typicalTone: "professional",
                    interactionCount: 1,
                    lastInteractionDate: dt
                )
            }
        }
        lock.lock()
        store.contacts = map
        let snap = store
        lock.unlock()
        persist(snap)
    }

    /// Read-only Contacts lookup via CNContactStore. Handles permission denial gracefully without blocking.
    static func lookupContact(query: String) async -> ToolOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .refused("Provide a name or email to look up.") }
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .denied || status == .restricted {
            return .refused("Contacts access is denied. Enable it in System Settings → Privacy & Security → Contacts to look up people.")
        }
        if status == .notDetermined {
            let granted = await withCheckedContinuation { cont in
                CNContactStore().requestAccess(for: .contacts) { ok, _ in cont.resume(returning: ok) }
            }
            if !granted { return .refused("Contacts permission was not granted.") }
        }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let store = CNContactStore()
                let keys: [CNKeyDescriptor] = [
                    CNContactGivenNameKey as CNKeyDescriptor,
                    CNContactFamilyNameKey as CNKeyDescriptor,
                    CNContactOrganizationNameKey as CNKeyDescriptor,
                    CNContactJobTitleKey as CNKeyDescriptor,
                    CNContactEmailAddressesKey as CNKeyDescriptor
                ]
                var matches: [CNContact] = []
                do {
                    if trimmed.contains("@") {
                        matches = try store.unifiedContacts(matching: CNContact.predicateForContacts(matchingEmailAddress: trimmed), keysToFetch: keys)
                    } else {
                        matches = try store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: trimmed), keysToFetch: keys)
                    }
                } catch { cont.resume(returning: .failed("Contacts lookup failed: \(error.localizedDescription)")); return }
                guard !matches.isEmpty else {
                    cont.resume(returning: .success("No contact found matching “\(trimmed)”.", coverage: .init(total: 0, returned: 0, bodiesRead: 0)))
                    return
                }
                let lines = matches.prefix(8).map { c -> String in
                    let fullName = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                    let org = [c.jobTitle, c.organizationName].filter { !$0.isEmpty }.joined(separator: " @ ")
                    let emails = c.emailAddresses.map { $0.value as String }.joined(separator: ", ")
                    return "• \(fullName.isEmpty ? "(No name)" : fullName)\(org.isEmpty ? "" : " (\(org))") — \(emails.isEmpty ? "no email" : emails)"
                }
                cont.resume(returning: .success(lines.joined(separator: "\n"), coverage: .init(total: matches.count, returned: min(8, matches.count), bodiesRead: 0, truncated: matches.count > 8)))
            }
        }
    }

    private var loadFailed = false

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode(VoiceMemoryFile.self, from: data)
            lock.lock(); store = decoded; lock.unlock()
        } catch {
            lock.lock(); loadFailed = true; lock.unlock()
        }
    }

    private func persist(_ snapshot: VoiceMemoryFile) {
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

    static func selfTest() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-voice-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let vm = VoiceAndMemoryStore(fileURL: tmp)
        let acc = UUID()
        let s1 = MailMessage(accountID: acc, uid: 1, mailbox: "Sent", role: .sent, fromName: "Me", fromAddr: "me@example.com", subject: "Q3 Budget", date: Date(), isRead: true, messageID: "<s1>", preview: "Hi Maya, looks great! Thanks!", toAddresses: "maya@northstar.com")
        let profile = vm.rebuildStyle(from: [s1])
        guard profile.sampleCount == 1, profile.preferredGreeting == "Hi", profile.preferredSignOff == "Thanks" else {
            throw MailError("WritingStyleProfile extraction failed")
        }
        vm.updateContactMemory(from: [s1], ownAddresses: ["me@example.com"])
        guard let mem = vm.contactMemory(for: "maya@northstar.com"), mem.interactionCount == 1, mem.lastTopics == ["Q3 Budget"] else {
            throw MailError("ContactMemory aggregation failed")
        }
        guard vm.draftingContext(for: "maya@northstar.com").contains("Q3 Budget") else {
            throw MailError("Drafting context missing contact memory")
        }
        vm.resetStyle()
        guard vm.styleProfile == nil else { throw MailError("Style reset failed") }
        print("Phase 5 VoiceAndMemoryStore OK")
    }
}
