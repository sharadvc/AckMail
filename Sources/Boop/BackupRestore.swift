import Foundation
import Darwin

/// Portable, unencrypted backup. Keychain secrets and cached message bodies are excluded.
@MainActor enum BackupRestore {
    private struct Archive: Codable {
        var version: Int
        var files: [String: Data]
        var preferences: Data
    }
    private static let names = ["accounts.json", "scheduled.json", "snoozed.json", "follow-up-reminders.json", "assistant-history.json", "composer-draft.json", "mail-organization.json"]
    private static var testDefaults: UserDefaults?
    private static var testDomain: String?
    private static var testHistoryKey: Data?
    private static var defaults: UserDefaults { testDefaults ?? .standard }
    private static var domain: String { testDomain ?? Bundle.main.bundleIdentifier ?? "com.sharad.boop" }
    private static let keys: Set<String> = ["appearanceTheme", "useContactPhotos", "useGravatarPhotos", "notificationAccount", "notificationSender", "notificationImportantOnly", "notchQuickReply", "autoArchiveVerificationCodes", "allowRemoteEmailImages", "notchEnabled", "refreshSeconds", "followUpDays", "assistantInstructions", "assistantReadsBodies", "aiModels", "codexEffort", "aiEngine", "unsubscribedSubscriptionIDs", "senderOpenCounts", "boop.onboarding.completed"]
    private static func allowed(_ key: String) -> Bool {
        let normalized = key.lowercased()
        guard !["password", "token", "secret", "credential", "apikey", "api.key"].contains(where: normalized.contains) else { return false }
        return (key.hasPrefix("ackmail.") && key != "ackmail.connectionAudit.v1") || keys.contains(key)
    }
    private static var directory: URL {
        AppModel.testingStoreDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Boop", isDirectory: true)
    }
    private static var pending: URL { directory.appendingPathComponent("pending-restore.json") }

    static func export() throws -> Data {
        var files: [String: Data] = [:]
        for name in names {
            let url = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                let raw = try Data(contentsOf: url)
                files[name] = name == "assistant-history.json" ? try historyPlaintext(raw) : raw
            }
        }
        let values = (defaults.persistentDomain(forName: domain) ?? [:]).filter { allowed($0.key) }
        let preferences = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        let archive = try JSONEncoder().encode(Archive(version: 1, files: files, preferences: preferences))
        guard archive.count <= 100_000_000 else { throw MailError("Backup exceeds the 100 MB import limit. Reduce local drafts/history or copy the app data folder manually.") }
        return archive
    }

    private static func historyPlaintext(_ data: Data) throws -> Data {
        let plain = try EncryptedHistoryStore.decrypt(data, overrideKeyData: testHistoryKey).plaintext
        try ChatModel.validateHistoryBackup(plain)
        return plain
    }

    private static func validate(_ data: Data) throws -> Archive {
        guard data.count <= 100_000_000 else { throw MailError("Backup is too large.") }
        var archive = try JSONDecoder().decode(Archive.self, from: data)
        guard archive.version == 1, Set(archive.files.keys).isSubset(of: Set(names)),
              let prefs = try PropertyListSerialization.propertyList(from: archive.preferences, format: nil) as? [String: Any],
              prefs.keys.allSatisfy(allowed) else { throw MailError("This backup is invalid or uses an unsupported version.") }
        let decoder = JSONDecoder()
        if let value = archive.files["accounts.json"] {
            let accounts = try decoder.decode([Account].self, from: value)
            guard Set(accounts.map(\.id)).count == accounts.count else { throw MailError("Backup contains duplicate accounts.") }
        }
        if let value = archive.files["mail-organization.json"] { _ = try decoder.decode(MailOrganization.self, from: value) }
        if let value = archive.files["composer-draft.json"] { _ = try decoder.decode(Draft.self, from: value) }
        if let value = archive.files["scheduled.json"] { _ = try decoder.decode([ScheduledMail].self, from: value) }
        if let value = archive.files["snoozed.json"] { _ = try decoder.decode([String: SnoozedMail].self, from: value) }
        if let value = archive.files["follow-up-reminders.json"] { _ = try decoder.decode([FollowUpReminder].self, from: value) }
        if let value = archive.files["assistant-history.json"] {
            archive.files["assistant-history.json"] = try historyPlaintext(value)
        }
        return archive
    }

    static func stage(_ data: Data) throws {
        let archive = try validate(data)
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(archive), to: pending)
    }

    static func writeExport(_ data: Data, to url: URL) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".ackmail-backup-\(UUID().uuidString)")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { try? FileManager.default.removeItem(at: temp) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        guard rename(temp.path, url.path) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        try PrivateFileStore.syncDirectory(url.deletingLastPathComponent())
    }

    /// Called before the model and scheduler start. Restored scheduled mail needs review.
    static func applyPending() throws {
        guard FileManager.default.fileExists(atPath: pending.path) else { return }
        let archive = try validate(Data(contentsOf: pending))
        guard let values = try PropertyListSerialization.propertyList(from: archive.preferences, format: nil) as? [String: Any] else {
            throw MailError("Backup preferences are invalid.")
        }
        var files = archive.files
        if let history = files["assistant-history.json"] {
            // Create/read the destination Keychain key before changing any file.
            files["assistant-history.json"] = try EncryptedHistoryStore.encrypt(history, overrideKeyData: testHistoryKey)
        }
        if let data = files["scheduled.json"] {
            var items = try JSONDecoder().decode([ScheduledMail].self, from: data)
            for index in items.indices {
                items[index].lastTried = Date()
                items[index].lastError = "Restored from backup. Review and reschedule before sending."
            }
            files["scheduled.json"] = try JSONEncoder().encode(items)
        }
        // Keep rollback copies until every write succeeds.
        var previous: [String: Data] = [:]
        for name in names {
            let url = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { previous[name] = try Data(contentsOf: url) }
        }
        // Preserve the before-image durably before the first replacement. A
        // process kill cannot run the in-memory rollback below. Keep this copy
        // until the user verifies the restore and removes it intentionally.
        let oldValues = (defaults.persistentDomain(forName: domain) ?? [:]).filter { allowed($0.key) }
        let oldPreferences = try PropertyListSerialization.data(fromPropertyList: oldValues, format: .binary, options: 0)
        let beforeImage = Archive(version: 1, files: previous, preferences: oldPreferences)
        let recovery = directory.appendingPathComponent("restore-recovery-\(UUID().uuidString).json")
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(beforeImage), to: recovery)
        do {
            for name in names {
                let url = directory.appendingPathComponent(name)
                if let data = files[name] { try PrivateFileStore.writeAtomically(data, to: url) }
                else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            }
        } catch {
            for name in names {
                let url = directory.appendingPathComponent(name)
                do {
                    if let data = previous[name] { try PrivateFileStore.writeAtomically(data, to: url) }
                    else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                } catch { StorageDiagnostics.record(StorageFailure(.backupRestore, error: error)) }
            }
            let failure = StorageFailure(.backupRestore, error: error)
            StorageDiagnostics.record(failure)
            throw failure
        }
        for key in (defaults.persistentDomain(forName: domain) ?? [:]).keys where allowed(key) { defaults.removeObject(forKey: key) }
        for (key, value) in values { defaults.set(value, forKey: key) }
        try FileManager.default.removeItem(at: pending)
        try PrivateFileStore.syncDirectory(directory)
    }

    static func selfTest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-backup-test-\(UUID().uuidString)")
        let suite = "ackmail.backup-test.\(UUID().uuidString)"
        guard let isolatedDefaults = UserDefaults(suiteName: suite) else { throw MailError("Could not create test preferences.") }
        AppModel.testingStoreDirectory = root
        testDefaults = isolatedDefaults
        testDomain = suite
        defer {
            isolatedDefaults.removePersistentDomain(forName: suite)
            AppModel.testingStoreDirectory = nil
            testDefaults = nil
            testDomain = nil
            testHistoryKey = nil
            try? FileManager.default.removeItem(at: root)
        }
        try PrivateFileStore.secureDirectory(root)
        let account = Account(preset: .gmail, email: "test@example.com", username: "test")
        let item = ScheduledMail(accountID: account.id, to: "recipient@example.com", cc: "", subject: "Test", body: "Hello", inReplyTo: nil, sendAt: Date().addingTimeInterval(3600))
        try PrivateFileStore.writeAtomically(JSONEncoder().encode([account]), to: root.appendingPathComponent("accounts.json"))
        try PrivateFileStore.writeAtomically(JSONEncoder().encode([item]), to: root.appendingPathComponent("scheduled.json"))
        var draft = Draft(); draft.accountID = account.id; draft.to = "draft@example.com"; draft.body = "Recovery text"
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(draft), to: root.appendingPathComponent("composer-draft.json"))
        var organization = MailOrganization(); organization.labels = ["Backup label"]
        let organizationURL = root.appendingPathComponent("mail-organization.json")
        try MailOrganizationPersistence.save(organization, to: organizationURL)
        let historyID = UUID()
        let conversation = ChatModel.Conversation(id: historyID, createdAt: Date(), updatedAt: Date(), title: "Private fixture", lines: [.init(role: .user, text: "private conversation")])
        let conversationObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(conversation))
        let historyFixture = try JSONSerialization.data(withJSONObject: ["version": 1, "activeID": historyID.uuidString, "conversations": [conversationObject]])
        let historyKey = Data(repeating: 0x37, count: 32)
        testHistoryKey = historyKey
        try ChatHistoryFileStore.write(historyFixture, to: root.appendingPathComponent("assistant-history.json"), overrideKeyData: historyKey)
        isolatedDefaults.set("fr", forKey: "ackmail.appLanguage")
        for key in ["ackmail.fixture.accessToken", "ackmail.fixture.password", "ackmail.fixture.apiKey"] {
            isolatedDefaults.set("ACKMAIL_SECRET_FIXTURE", forKey: key)
        }
        let backup = try export()
        let archive = try JSONDecoder().decode(Archive.self, from: backup)
        guard archive.files["assistant-history.json"] == historyFixture else {
            throw MailError("Backup cannot port encrypted assistant history to another Mac")
        }
        let exportedPreferences = try PropertyListSerialization.propertyList(from: archive.preferences, format: nil) as? [String: Any] ?? [:]
        guard !exportedPreferences.values.contains(where: { ($0 as? String) == "ACKMAIL_SECRET_FIXTURE" }) else {
            throw MailError("Backup exported a credential preference")
        }
        let accountJSON = String(decoding: try JSONEncoder().encode(account), as: UTF8.self).lowercased()
        guard !accountJSON.contains("password"), !accountJSON.contains("access_token"), !accountJSON.contains("refresh_token") else {
            throw MailError("Account metadata contains credential fields")
        }
        let decodedBackup = try validate(backup)
        guard decodedBackup.files["mail-organization.json"] != nil else { throw MailError("Backup omitted mail organization") }
        try stage(backup)
        do { try stage(Data("invalid".utf8)); throw MailError("Invalid backup was accepted.") } catch is DecodingError { }
        var invalidHistory = archive
        invalidHistory.files["assistant-history.json"] = Data("{}".utf8)
        let validPending = try Data(contentsOf: pending)
        do { try stage(JSONEncoder().encode(invalidHistory)); throw MailError("Invalid history backup was accepted") }
        catch is DecodingError {}
        guard try Data(contentsOf: pending) == validPending else { throw MailError("Rejected backup replaced a valid pending restore") }
        // Previously exported encrypted envelopes are accepted only when their
        // original key is available, and normalized before relaunch.
        var legacy = archive
        legacy.files["assistant-history.json"] = try Data(contentsOf: root.appendingPathComponent("assistant-history.json"))
        try stage(JSONEncoder().encode(legacy))
        let destinationKey = Data(repeating: 0x38, count: 32)
        testHistoryKey = destinationKey
        isolatedDefaults.set("en", forKey: "ackmail.appLanguage")
        try applyPending()
        let restoredHistory = try Data(contentsOf: root.appendingPathComponent("assistant-history.json"))
        guard restoredHistory != historyFixture,
              try EncryptedHistoryStore.decrypt(restoredHistory, overrideKeyData: destinationKey).plaintext == historyFixture else {
            throw MailError("History backup did not re-encrypt with the destination key")
        }
        let restored = try JSONDecoder().decode([ScheduledMail].self, from: Data(contentsOf: root.appendingPathComponent("scheduled.json")))
        let recoveredDraft = try JSONDecoder().decode(Draft.self, from: Data(contentsOf: root.appendingPathComponent("composer-draft.json")))
        guard recoveredDraft.to == draft.to, recoveredDraft.body == draft.body else { throw MailError("Backup lost composer draft") }
        guard isolatedDefaults.string(forKey: "ackmail.appLanguage") == "fr", restored.count == 1,
              restored[0].lastTried != nil, restored[0].lastError != nil,
              !FileManager.default.fileExists(atPath: pending.path) else { throw MailError("Backup round trip failed.") }
    }
}
