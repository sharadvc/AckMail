import CryptoKit
import AppKit
import Foundation

/// Redacts obvious secrets (API keys, OTPs, temporary passwords) before sending email content to cloud AI models.
enum SecretRedactor {
    private static let patterns: [(name: String, regex: NSRegularExpression)] = {
        let defs: [(String, String)] = [
            ("API_KEY", #"\b(?:sk-(?:ant-|proj-)?[A-Za-z0-9_\-]{20,}|(?:sk|rk)_live_[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_\-]{30,}|gh[pousr]_[A-Za-z0-9]{24,}|AKIA[0-9A-Z]{16}|xox[baprs]-[0-9A-Za-z\-]{16,})\b"#),
            ("BEARER_TOKEN", #"(?i)\b(Bearer)\s+([A-Za-z0-9._~+/\-]{20,}=*)"#),
            ("OTP_CODE", #"(?i)((?:verification|security|one[- ]time|login|sign[- ]in|auth(?:entication)?)\s+code|otp)\s*(?:is|:|#)?\s*([0-9]{4,8})\b"#),
            ("TEMP_PASSWORD", #"(?i)((?:temporary|one[- ]time|initial)\s+password|reset\s+token)\s*(?:is|:)\s*(\S{6,64})"#)
        ]
        return defs.compactMap { name, pat in
            guard let rx = try? NSRegularExpression(pattern: pat) else { return nil }
            return (name, rx)
        }
    }()

    static func redact(_ text: String) -> (redacted: String, count: Int) {
        guard !text.isEmpty else { return (text, 0) }
        var current = text
        var total = 0
        for (name, rx) in patterns {
            let ns = current as NSString
            let matches = rx.matches(in: current, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            var mutable = current
            for match in matches.reversed() {
                let targetRange: NSRange = match.numberOfRanges >= 3 ? match.range(at: 2) : match.range(at: 0)
                guard let swiftRange = Range(targetRange, in: mutable) else { continue }
                mutable.replaceSubrange(swiftRange, with: "[REDACTED_\(name)]")
                total += 1
            }
            current = mutable
        }
        return (current, total)
    }
}

/// AES-GCM encryption at rest for assistant-history.json, with key stored in macOS Keychain.
/// Transparently migrates legacy plaintext JSON on read.
enum EncryptedHistoryStore {
    private static let keyID = "ackmail.aiHistoryKey.v1"
    private static let magic = Data("ACKENC1:".utf8)

    private static let keyLock = NSLock()
    private static var cachedKey: SymmetricKey?

    private static func symmetricKey(overrideKeyData: Data? = nil, createIfMissing: Bool) throws -> SymmetricKey {
        if let overrideKeyData { return SymmetricKey(data: overrideKeyData) }
        keyLock.lock(); defer { keyLock.unlock() }
        if let cachedKey { return cachedKey }
        if let stored = try Keychain.read(keyID) {
            guard let data = Data(base64Encoded: stored), data.count == 32 else {
                throw MailError("The AI history encryption key is invalid.")
            }
            let key = SymmetricKey(data: data)
            cachedKey = key
            return key
        }
        guard createIfMissing else { throw MailError("The AI history encryption key is missing from Keychain.") }
        let fresh = SymmetricKey(size: .bits256)
        let raw = fresh.withUnsafeBytes { Data($0) }
        try Keychain.set(raw.base64EncodedString(), for: keyID)
        cachedKey = fresh
        return fresh
    }

    static func encrypt(_ plaintext: Data, overrideKeyData: Data? = nil) throws -> Data {
        let key = try symmetricKey(overrideKeyData: overrideKeyData, createIfMissing: true)
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else { throw MailError("Could not seal AI history.") }
        return magic + combined
    }

    static func decrypt(_ data: Data, overrideKeyData: Data? = nil) throws -> (plaintext: Data, wasPlaintext: Bool) {
        if data.starts(with: magic) {
            let payload = data.dropFirst(magic.count)
            let box = try AES.GCM.SealedBox(combined: payload)
            let key = try symmetricKey(overrideKeyData: overrideKeyData, createIfMissing: false)
            return (try AES.GCM.open(box, using: key), false)
        }
        // Legacy plaintext JSON -> caller can re-encrypt transparently
        return (data, true)
    }
}

/// Tracks untrusted data taint within a single AckAI turn to defend against prompt injection.
struct TurnTaintTracker {
    private(set) var isTainted = false
    private(set) var sourceAttribution: [(sender: String, subject: String)] = []
    private(set) var untrustedReadsCount = 0

    mutating func recordUntrustedRead(sender: String, subject: String) {
        isTainted = true
        untrustedReadsCount += 1
        if !sourceAttribution.contains(where: { $0.sender == sender && $0.subject == subject }) {
            sourceAttribution.append((sender: sender, subject: subject))
        }
    }

    var approvalContextNote: String {
        guard isTainted, let latest = sourceAttribution.last else { return "" }
        return "Triggered after reading email from \(latest.sender) — “\(latest.subject)”"
    }
}

/// Per-engine explicit user consent for sending mail content to cloud vs on-device models.
enum AIConsentStore {
    private static let key = "ackmail.aiEngineConsent.v1"
    private static let lock = NSLock()
    @MainActor static var testingDecision: ((Assistant.Engine) -> Bool)?

    static func consentedEngines() -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }
    static func hasConsented(engine: Assistant.Engine) -> Bool { consentedEngines().contains(engine.rawValue) }
    static func grantConsent(for engine: Assistant.Engine) {
        lock.lock(); defer { lock.unlock() }
        var set = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        set.insert(engine.rawValue)
        UserDefaults.standard.set(Array(set), forKey: key)
    }
    static func revokeAll() {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: key)
    }
    static func ensureConsent(for engine: Assistant.Engine) async -> Bool {
        await AIConsentCoordinator.shared.authorize(provider: engine.rawValue,
            check: { hasConsented(engine: engine) }, save: { grantConsent(for: engine) }, request: {
                await MainActor.run {
                    if AppModel.testingStoreDirectory != nil, let testingDecision { return testingDecision(engine) }
                    guard NSApp?.isRunning == true else { return false }
                    let alert = NSAlert()
                    alert.messageText = "Allow AckAI to use \(engine.title)?"
                    alert.informativeText = "Selected account headers, permitted email and attachment excerpts, requested calendar/contact tool results, your messages and standing instructions may be sent to this provider or its configured CLI service. Account selection and body-access settings still apply. No mail change is authorized by this permission. You can reset provider consent in Settings."
                    alert.addButton(withTitle: "Allow for this provider")
                    alert.addButton(withTitle: "Don't allow")
                    return alert.runModal() == .alertFirstButtonReturn
                }
            })
    }
}

/// In-memory inspector of exact prompts and tool outputs sent to the model ("What was sent to the model").
struct PromptAuditEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let engine: String
    let model: String
    let systemPrefix: String
    let userPayload: String
    let responsePreview: String
    let redactedSecretsCount: Int
}

final class PromptAuditLog {
    static let shared = PromptAuditLog()
    private let lock = NSLock()
    private var entries: [PromptAuditEntry] = []

    func record(_ entry: PromptAuditEntry) {
        lock.lock()
        entries.insert(entry, at: 0)
        if entries.count > 30 { entries = Array(entries.prefix(30)) }
        lock.unlock()
    }

    func recent() -> [PromptAuditEntry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    func clear() {
        lock.lock(); entries.removeAll(); lock.unlock()
    }
}

enum SecurityHardeningTests {
    static func selfTest() throws {
        // 1. Secret redaction
        let sample = "Your verification code is 849201. Also key sk-proj-abcdefghijklmnopqrstuvwxyz123456 and temporary password: MySecret99!"
        let (redacted, count) = SecretRedactor.redact(sample)
        guard count == 3,
              !redacted.contains("849201"),
              !redacted.contains("sk-proj-"),
              !redacted.contains("MySecret99!"),
              redacted.contains("[REDACTED_OTP_CODE]"),
              redacted.contains("[REDACTED_API_KEY]"),
              redacted.contains("[REDACTED_TEMP_PASSWORD]") else {
            throw MailError("SecretRedactor failed: \(redacted) (count=\(count))")
        }

        let bearer = "Bearer abcdefghijklmnopqrstu+/=="
        let stripe = "sk_live_abcdefghijklmnopqrstuvwxyz123456"
        let protected = SecretRedactor.redact(bearer + " " + stripe)
        guard protected.count == 2, !protected.redacted.contains("abcdefghijklmnopqrstu"),
              !protected.redacted.contains(stripe), !protected.redacted.contains("+/==") else {
            throw MailError("Bearer or Stripe token was not fully redacted")
        }

        // 2. AES-GCM encryption at rest + plaintext migration
        let testKey = Data((0..<32).map { UInt8($0) })
        let plain = Data("{\"conversations\":[]}".utf8)
        let enc = try EncryptedHistoryStore.encrypt(plain, overrideKeyData: testKey)
        guard enc != plain else { throw MailError("History was not encrypted") }
        let dec = try EncryptedHistoryStore.decrypt(enc, overrideKeyData: testKey)
        guard dec.plaintext == plain, !dec.wasPlaintext else { throw MailError("Encrypted history round-trip failed") }
        let legacy = try EncryptedHistoryStore.decrypt(plain, overrideKeyData: testKey)
        guard legacy.plaintext == plain, legacy.wasPlaintext else { throw MailError("Legacy plaintext migration failed") }

        // 3. Taint tracker
        var taint = TurnTaintTracker()
        taint.recordUntrustedRead(sender: "evil@attacker.com", subject: "Invoice")
        guard taint.isTainted, taint.approvalContextNote.contains("evil@attacker.com") else {
            throw MailError("TurnTaintTracker failed")
        }
        print("Phase 7 SecretRedactor, EncryptedHistoryStore & TurnTaintTracker OK")
    }
}
