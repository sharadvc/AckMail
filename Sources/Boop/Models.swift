import Foundation
import CryptoKit

enum Security: String, Codable, CaseIterable, Identifiable {
    case ssl, starttls, none
    var id: String { rawValue }
    var label: String {
        switch self { case .ssl: return "SSL/TLS"; case .starttls: return "STARTTLS"; case .none: return "None" }
    }
}

enum Preset: String, Codable, CaseIterable, Identifiable {
    case gmail, outlook, icloud, yahoo, aol, fastmail, zoho, proton, custom
    var id: String { rawValue }
    func normalizedPassword(_ password: String) -> String {
        self == .gmail ? password.filter { !$0.isWhitespace } : password
    }
    var title: String {
        switch self {
        case .gmail: return "Gmail"
        case .outlook: return "Outlook"
        case .icloud: return "iCloud"
        case .fastmail: return "Fastmail"
        case .yahoo: return "Yahoo Mail"
        case .aol: return "AOL Mail"
        case .zoho: return "Zoho Mail"
        case .proton: return "Proton Mail"
        case .custom: return "Other (IMAP)"
        }
    }
    var symbol: String {
        switch self {
        case .gmail: return "envelope.badge"
        case .outlook: return "envelope.circle"
        case .icloud: return "icloud"
        case .fastmail: return "paperplane"
        case .yahoo: return "y.circle"
        case .aol: return "a.circle"
        case .zoho: return "z.circle"
        case .proton: return "lock.shield"
        case .custom: return "server.rack"
        }
    }
    /// Zoho runs one regional copy per domain. Hosts are imap.zoho.<suffix> and smtp.zoho.<suffix>.
    static let zohoRegions: [(suffix: String, label: String)] = [
        ("com", "United States (zoho.com)"),
        ("eu", "Europe (zoho.eu)"),
        ("in", "India (zoho.in)"),
        ("com.au", "Australia (zoho.com.au)"),
    ]

    var authLabel: String {
        switch self {
        case .gmail: return "App password"
        case .outlook: return "Microsoft sign-in"
        case .custom: return "IMAP settings"
        case .proton: return "Proton Bridge"
        default: return "App password"
        }
    }
    /// Where to create an app password for this provider.
    var appPasswordURL: String? {
        switch self {
        case .gmail: return "https://myaccount.google.com/apppasswords"
        case .proton: return "https://proton.me/support/protonmail-bridge-install"
        case .icloud: return "https://account.apple.com/account/manage"
        case .yahoo: return "https://login.yahoo.com/account/security"
        case .aol: return "https://login.aol.com/account/security"
        case .fastmail: return "https://app.fastmail.com/settings/security/integrations"
        case .zoho: return "https://accounts.zoho.com/home#security/app_password"
        default: return nil
        }
    }
    var steps: [String] {
        switch self {
        case .icloud: return ["Sign in to your Apple Account and open Sign-In and Security.", "Choose App-Specific Passwords and create one named AckMail.", "Paste it below with your @icloud.com address."]
        case .yahoo: return ["Open Yahoo Account Security.", "Choose Generate app password (turn on 2-step verification first if asked).", "Paste the password below."]
        case .aol: return ["Open AOL Account Security.", "Choose Generate app password.", "Paste the password below."]
        case .fastmail: return ["Open Settings → Privacy & Security → Integrations.", "Create a new app password with IMAP and SMTP access.", "Paste it below."]
        case .zoho: return ["In Zoho Mail, go to Settings → Mail Accounts → IMAP Access and turn IMAP on.", "Open Zoho Account Security and create an app password.", "Paste it below. Pick your Zoho region above if your account isn't on zoho.com."]
        case .gmail: return ["Turn on 2-Step Verification for your Google account.", "Create an app password named AckMail.", "Paste it below."]
        case .proton: return ["Install Proton Mail Bridge and sign in to your paid Proton account.", "In Bridge, open Mailbox details and copy its email address, username and generated password.", "Check that AckMail's local ports and TLS settings match Bridge. Bridge uses its own certificate."]
        default: return []
        }
    }
    var oauthProvider: OAuthProvider? {
        switch self { case .outlook: return .microsoft; default: return nil }
    }
    struct Servers {
        var imapHost: String, imapPort: Int, imapSecurity: Security
        var smtpHost: String, smtpPort: Int, smtpSecurity: Security
        var insecureTLS = false
        var trash: String
    }
    var servers: Servers {
        switch self {
        case .gmail:
            return Servers(imapHost: "imap.gmail.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.gmail.com", smtpPort: 465, smtpSecurity: .ssl, trash: "[Gmail]/Trash")
        case .outlook:
            return Servers(imapHost: "outlook.office365.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.office365.com", smtpPort: 587, smtpSecurity: .starttls, trash: "Deleted Items")
        case .icloud:
            return Servers(imapHost: "imap.mail.me.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.mail.me.com", smtpPort: 587, smtpSecurity: .starttls, trash: "Deleted Messages")
        case .aol:
            return Servers(imapHost: "imap.aol.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.aol.com", smtpPort: 465, smtpSecurity: .ssl, trash: "Trash")
        case .zoho:
            return Servers(imapHost: "imap.zoho.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.zoho.com", smtpPort: 465, smtpSecurity: .ssl, trash: "Trash")
        case .fastmail:
            return Servers(imapHost: "imap.fastmail.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.fastmail.com", smtpPort: 465, smtpSecurity: .ssl, trash: "Trash")
        case .yahoo:
            return Servers(imapHost: "imap.mail.yahoo.com", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "smtp.mail.yahoo.com", smtpPort: 465, smtpSecurity: .ssl, trash: "Trash")
        case .proton:
            return Servers(imapHost: "127.0.0.1", imapPort: 1143, imapSecurity: .starttls,
                           smtpHost: "127.0.0.1", smtpPort: 1025, smtpSecurity: .starttls, trash: "Trash")
        case .custom:
            return Servers(imapHost: "", imapPort: 993, imapSecurity: .ssl,
                           smtpHost: "", smtpPort: 465, smtpSecurity: .ssl, trash: "Trash")
        }
    }
}

struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var preset: Preset
    var email: String
    var username: String
    var imapHost: String
    var imapPort: Int
    var imapSecurity: Security
    var smtpHost: String
    var smtpPort: Int
    var smtpSecurity: Security
    var insecureTLS: Bool
    var insecureTLSConsent: String? = nil
    var trashFolder: String
    var oauth: OAuthProvider?
    var oauthClientID: String? = nil
    // Older accounts predate these timestamps; nil means the date is unknown.
    var addedAt: Date? = nil
    var lastSyncedAt: Date? = nil

    init(preset: Preset, email: String, username: String) {
        let s = preset.servers
        self.preset = preset; self.email = email; self.username = username
        imapHost = s.imapHost; imapPort = s.imapPort; imapSecurity = s.imapSecurity
        smtpHost = s.smtpHost; smtpPort = s.smtpPort; smtpSecurity = s.smtpSecurity
        insecureTLS = false; trashFolder = s.trash
    }
    var tlsConsentScope: String {
        [id.uuidString, imapHost.lowercased(), String(imapPort), imapSecurity.rawValue,
         smtpHost.lowercased(), String(smtpPort), smtpSecurity.rawValue].joined(separator: "|")
    }

    func validateTLSConsent() throws {
        guard !insecureTLS || insecureTLSConsent == tlsConsentScope else {
            throw MailError("Certificate validation is disabled without current consent. Review this account in Settings → Accounts.")
        }
    }

    var initial: String { String(email.prefix(1)).uppercased() }
}

struct MailAlias: Codable, Identifiable, Hashable {
    var id = UUID()
    var address = ""
    var replyTo = ""
    /// Nil inherits the account signature. An explicitly empty string sends no signature.
    var signature: String?
}

enum MailAliasStore {
    private static let key = "ackmail.senderAliases.v1"
    static func all() -> [String: [MailAlias]] {
        guard let data = UserDefaults.standard.string(forKey: key)?.data(using: .utf8),
              let aliases = try? JSONDecoder().decode([String: [MailAlias]].self, from: data) else { return [:] }
        return aliases
    }
    static func aliases(for accountID: UUID) -> [MailAlias] { all()[accountID.uuidString] ?? [] }
    static func save(_ aliases: [String: [MailAlias]]) {
        guard let data = try? JSONEncoder().encode(aliases), let json = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(json, forKey: key)
    }
    static func save(_ aliases: [MailAlias], for accountID: UUID) {
        var values = all()
        values[accountID.uuidString] = aliases
        save(values)
    }
    static func replyIdentity(accountID: UUID, recipients: String?) -> MailAlias? {
        let addresses = Set(MIME.emailAddresses(recipients ?? "").map { $0.lowercased() })
        return aliases(for: accountID).first { addresses.contains($0.address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
    }
}

enum FolderRole: String, CaseIterable, Identifiable, Codable {
    case inbox, drafts, sent, archive, junk, trash, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .inbox: return "Inbox"
        case .drafts: return "Drafts"
        case .sent: return "Sent"
        case .archive: return "Archive"
        case .junk: return "Junk"
        case .trash: return "Trash"
        case .other: return "Other folders"
        }
    }
    var symbol: String {
        switch self {
        case .inbox: return "tray"
        case .drafts: return "doc.text"
        case .sent: return "paperplane"
        case .archive: return "archivebox"
        case .junk: return "exclamationmark.octagon"
        case .trash: return "trash"
        case .other: return "folder"
        }
    }
}

enum MailPriority: Equatable { case important, other }
enum MailCategory: String, Codable, CaseIterable { case primary, updates, promotions
    var title: String { switch self { case .primary: return "Primary"; case .updates: return "Updates"; case .promotions: return "Promos" } }
}

struct MailOrganization: Codable {
    var labels: [String] = []
    var messageLabels: [String: [String]] = [:]
    var categories: [String: MailCategory] = [:]
    var importanceOverrides: [String: Bool]? = nil

    static func key(for message: MailMessage) -> String {
        let id = message.messageID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return message.accountID.uuidString + "|" + (id.isEmpty ? "local:" + message.id : "message:" + id)
    }
}

enum MailThreadStyle {
    static let key = "ackmail.threadStyles.v1"
    static func isClassic(for accountID: UUID) -> Bool {
        guard let data = UserDefaults.standard.string(forKey: key)?.data(using: .utf8),
              let styles = try? JSONDecoder().decode([String: String].self, from: data) else { return false }
        return styles[accountID.uuidString] == "classic"
    }
}

enum MailRuleAction: String, Codable, CaseIterable, Identifiable, Equatable {
    case archive, junk, trash, markRead
    var id: String { rawValue }
    var title: String {
        switch self { case .archive: return "Archive"; case .junk: return "Move to Junk"; case .trash: return "Move to Trash"; case .markRead: return "Mark as Read" }
    }
}

struct MailRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var enabled = true
    /// Empty means the rule applies to every connected account.
    var accountID = ""
    var senderContains = ""
    var subjectContains = ""
    var bodyContains = ""
    var mailingListContains: String? = nil
    var action: MailRuleAction = .archive

    var needsBody: Bool { !bodyContains.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func matchesHeaders(_ message: MailMessage) -> Bool {
        guard enabled, accountID.isEmpty || accountID == message.accountID.uuidString else { return false }
        let sender = senderContains.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = subjectContains.trimmingCharacters(in: .whitespacesAndNewlines)
        let mailingList = (mailingListContains ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sender.isEmpty || !subject.isEmpty || !mailingList.isEmpty || needsBody else { return false }
        if !mailingList.isEmpty && !(message.listID ?? "").localizedCaseInsensitiveContains(mailingList) { return false }
        if !sender.isEmpty && !message.sender.localizedCaseInsensitiveContains(sender) && !message.fromAddr.localizedCaseInsensitiveContains(sender) { return false }
        if !subject.isEmpty && !message.subject.localizedCaseInsensitiveContains(subject) { return false }
        return true
    }

    func matches(_ message: MailMessage, body: String) -> Bool {
        matchesHeaders(message) && (!needsBody || body.localizedCaseInsensitiveContains(bodyContains.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}

enum MailRuleStore {
    private static let key = "ackmail.rules.v1"
    static func all() -> [MailRule] {
        guard let data = UserDefaults.standard.string(forKey: key)?.data(using: .utf8),
              let rules = try? JSONDecoder().decode([MailRule].self, from: data) else { return [] }
        return rules
    }
    static func save(_ rules: [MailRule]) {
        guard let data = try? JSONEncoder().encode(rules), let json = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(json, forKey: key)
    }
}

enum MailSenderBlocklist {
    private static let key = "ackmail.blockedSenders.v1"
    static func all() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
    static func contains(_ address: String) -> Bool { all().contains(address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
    static func add(_ address: String) {
        let normalized = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.contains("@") else { return }
        var values = all(); values.insert(normalized)
        UserDefaults.standard.set(values.sorted(), forKey: key)
    }
    static func remove(_ address: String) {
        var values = all(); values.remove(address.lowercased())
        UserDefaults.standard.set(values.sorted(), forKey: key)
    }
}

enum MailSenderSafety {
    private static let brandDomains: [String: [String]] = [
        "apple": ["apple.com", "icloud.com"], "google": ["google.com", "googlemail.com"],
        "paypal": ["paypal.com"], "microsoft": ["microsoft.com", "live.com", "outlook.com"],
        "amazon": ["amazon.com", "amazon.co.uk", "amazon.in"], "netflix": ["netflix.com"]
    ]

    static func warning(senderName: String, address: String) -> String? {
        let name = senderName.lowercased()
        let domain = address.split(separator: "@").last?.lowercased() ?? ""
        guard !domain.isEmpty else { return nil }
        for (brand, officialDomains) in brandDomains where name.contains(brand) {
            if officialDomains.contains(where: { domain == $0 || domain.hasSuffix("." + $0) }) { continue }
            return "This sender uses \(domain), which doesn’t match the expected \(brand.capitalized) domain."
        }
        let hostLabel = domain.split(separator: ".").first.map(String.init) ?? domain
        for brand in brandDomains.keys where hostLabel != brand && editDistanceAtMostOne(hostLabel, brand) {
            return "The sender domain \(domain) looks similar to \(brand.capitalized) and may be impersonating it."
        }
        return nil
    }

    static func editDistanceAtMostOne(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs), b = Array(rhs)
        guard abs(a.count - b.count) <= 1 else { return false }
        var i = 0, j = 0, edits = 0
        while i < a.count && j < b.count {
            if a[i] == b[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if a.count > b.count { i += 1 }
            else if b.count > a.count { j += 1 }
            else { i += 1; j += 1 }
        }
        if i < a.count || j < b.count { edits += 1 }
        return edits <= 1
    }
}

struct Folder: Hashable {
    var name: String
    var role: FolderRole?
}

struct MailMessage: Identifiable, Hashable, Codable {
    var id: String { "\(accountID.uuidString)-\(mailbox)-\(uid)" }
    var accountID: UUID
    var uid: UInt32
    var mailbox: String
    var role: FolderRole
    var fromName: String
    var fromAddr: String
    var subject: String
    var date: Date?
    var isRead: Bool {
        didSet {
            if providerFlags != nil {
                if isRead { providerFlags?.insert("\\seen") }
                else { providerFlags?.remove("\\seen") }
            }
        }
    }
    var messageID: String
    var preview: String
    var toAddresses: String? = nil
    var references: String? = nil
    var inReplyTo: String? = nil
    var threadMetadataVersion: Int? = nil
    var listUnsubscribe: String? = nil
    var listUnsubscribePost: String? = nil
    var listID: String? = nil
    var autoSubmitted: String? = nil
    var precedence: String? = nil
    var providerFlagged: Bool? = nil
    var providerFlags: Set<String>? = nil
    var sender: String { fromName.isEmpty ? fromAddr : fromName }
    /// Fast local tab classification. It uses message headers and text already
    /// downloaded to this Mac; it never changes server labels or folder state.
    var smartCategory: MailCategory { MailClassification.decide(self).category }
    var priority: MailPriority { providerFlagged == true ? .important : .other }
    var threadKey: String {
        fastThreadKey(accountUUIDString: accountID.uuidString)
    }

    /// Zero-NSCharacterSet threadKey computation reusing a precomputed account UUID string.
    func fastThreadKey(accountUUIDString: String) -> String {
        let key: String
        if let refs = references, let token = Self.firstNonWhitespaceToken(in: refs) {
            key = token
        } else if let reply = inReplyTo, let trimmed = Self.trimmedASCII(reply), !trimmed.isEmpty {
            key = trimmed
        } else if let trimmedOwn = Self.trimmedASCII(messageID), !trimmedOwn.isEmpty {
            key = trimmedOwn
        } else {
            key = "\(accountUUIDString)-\(mailbox)-\(uid)"
        }
        return "\(accountUUIDString)|\(Self.fastLowercased(key))"
    }

    @inline(__always)
    static func fastLowercased(_ s: String) -> String {
        var needsLower = false
        for b in s.utf8 {
            if b >= 128 { return s.lowercased() }
            if b >= 65 && b <= 90 { needsLower = true }
        }
        if !needsLower { return s }
        var bytes = [UInt8](s.utf8)
        for i in 0..<bytes.count {
            let b = bytes[i]
            if b >= 65 && b <= 90 { bytes[i] = b &+ 32 }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    @inline(__always)
    private static func isASCIIWhitespace(_ b: UInt8) -> Bool {
        b == 32 || b == 9 || b == 10 || b == 13
    }

    private static func trimmedASCII(_ s: String) -> String? {
        guard !s.isEmpty else { return nil }
        let utf8 = s.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end && isASCIIWhitespace(utf8[start]) {
            utf8.formIndex(after: &start)
        }
        while end > start {
            let prev = utf8.index(before: end)
            if isASCIIWhitespace(utf8[prev]) { end = prev } else { break }
        }
        if start == end { return nil }
        if start == utf8.startIndex && end == utf8.endIndex { return s }
        return String(s[start..<end])
    }

    private static func firstNonWhitespaceToken(in s: String) -> String? {
        guard !s.isEmpty else { return nil }
        let utf8 = s.utf8
        var start = utf8.startIndex
        let end = utf8.endIndex
        while start < end && isASCIIWhitespace(utf8[start]) {
            utf8.formIndex(after: &start)
        }
        guard start < end else { return nil }
        var tokEnd = start
        while tokEnd < end && !isASCIIWhitespace(utf8[tokEnd]) {
            utf8.formIndex(after: &tokEnd)
        }
        if start == utf8.startIndex && tokEnd == end { return s }
        return String(s[start..<tokEnd])
    }
}

struct MailSubscription: Identifiable, Hashable {
    let accountID: UUID
    let sender: String
    let fromAddr: String
    let listID: String?
    let latestSubject: String
    let latestDate: Date?
    let listUnsubscribe: String
    let listUnsubscribePost: String?
    var messageCount: Int

    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    var id: String {
        let normalizedListID = listID?.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\r\n")).lowercased()
        let normalizedAddress = fromAddr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let identity = normalizedListID.flatMap { $0.isEmpty ? nil : $0 }
            ?? (normalizedAddress.isEmpty ? unsubscribeURIs.first?.lowercased() : "sender:\(normalizedAddress)")
            ?? sender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data("\(accountID.uuidString.lowercased())|\(identity)".utf8))
        var out = [UInt8]()
        out.reserveCapacity(64)
        for byte in digest {
            out.append(Self.hexDigits[Int(byte >> 4)])
            out.append(Self.hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    var unsubscribeURIs: [String] {
        var result: [String] = []
        let bytes = Array(listUnsubscribe.utf8)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 60 { // '<'
                var j = i + 1
                var valid = true
                while j < bytes.count && bytes[j] != 62 { // '>'
                    if bytes[j] == 60 { valid = false; break }
                    j += 1
                }
                if valid && j < bytes.count && bytes[j] == 62 {
                    let raw = String(decoding: bytes[(i + 1)..<j], as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !raw.isEmpty { result.append(raw) }
                    i = j + 1
                    continue
                }
            }
            i += 1
        }
        return result
    }

    var oneClickURL: URL? {
        let postValue = listUnsubscribePost?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard postValue?.caseInsensitiveCompare("List-Unsubscribe=One-Click") == .orderedSame else { return nil }
        return unsubscribeURIs.compactMap(URL.init(string:)).first { $0.scheme?.lowercased() == "https" }
    }

    var mailtoURL: URL? {
        unsubscribeURIs.compactMap(URL.init(string:)).first { $0.scheme?.lowercased() == "mailto" }
    }

    var webpageURL: URL? {
        unsubscribeURIs.compactMap(URL.init(string:)).first { $0.scheme?.lowercased() == "https" }
    }
}

struct InboxSnapshot { var messages: [MailMessage]; var unseen: Int }

struct SnoozedMail: Codable {
    let message: MailMessage
    let until: Date
}

struct FollowUpReminder: Codable, Identifiable {
    var id: String { message.id }
    var message: MailMessage
    var due: Date
    var state: State = .waiting
    var lastChecked: Date?
    var error: String?
    enum State: String, Codable { case waiting, ready, replied, checkFailed }
}

struct OutgoingAttachment: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var data: Data
}

struct Draft: Codable, Sendable {
    var accountID: UUID?
    var fromAddress: String?
    var replyToAddress: String?
    var signature: String?
    var to = ""
    var cc = ""
    var bcc = ""
    var attachments: [OutgoingAttachment] = []
    var html: String? = nil
    var subject = ""
    var body = ""
    var inReplyTo: String?
}

struct MailError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

private let regexCache = NSCache<NSString, NSRegularExpression>()

extension String {
    func captures(_ pattern: String) -> [String]? {
        let key = pattern as NSString
        let re: NSRegularExpression
        if let cached = regexCache.object(forKey: key) {
            re = cached
        } else {
            guard let compiled = try? NSRegularExpression(pattern: pattern) else { return nil }
            regexCache.setObject(compiled, forKey: key)
            re = compiled
        }
        guard let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: self).map { String(self[$0]) } ?? ""
        }
    }
}

/// A message queued to send later. Stored in scheduled.json.
struct ScheduledMail: Identifiable, Codable, Hashable {
    var id = UUID()
    var accountID: UUID
    var fromAddress: String? = nil
    var replyToAddress: String? = nil
    var signature: String? = nil
    var to: String
    var cc: String
    var bcc: String? = nil
    var attachments: [OutgoingAttachment]? = nil
    var html: String? = nil
    var subject: String
    var body: String
    var inReplyTo: String?
    var sendAt: Date
    var lastError: String?
    var lastTried: Date?
}

/// Compact, bounds-checked binary codec for `[UUID: [String: [UInt32: MailMessage]]]`.
/// ~15-20x faster than JSONEncoder/JSONDecoder on 50,000+ cached messages, slashing launch and save times.
enum MailCacheBinaryCodec {
    private static let magic: [UInt8] = [0x41, 0x4D, 0x43, 0x42] // "AMCB"
    private static let version: UInt32 = 2

    /// Preserve an exact v1 before-image before the first v2 write. v1 remains
    /// readable; this backup also supports returning to a previous app build.
    static func prepareUpgrade(in directory: URL) throws {
        let original = directory.appendingPathComponent("cache.bin")
        guard FileManager.default.fileExists(atPath: original.path) else { return }
        guard try original.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return }
        let data = try Data(contentsOf: original, options: .mappedIfSafe)
        guard data.count >= 8, Array(data.prefix(8)) == magic + [1, 0, 0, 0] else { return }
        let backup = directory.appendingPathComponent("cache-v1-backup-\(UUID().uuidString).bin")
        try PrivateFileStore.writeAtomically(data, to: backup)
    }

    static func encode(_ cache: [UUID: [String: [UInt32: MailMessage]]]) -> Data {
        var totalMessages = 0
        for folders in cache.values {
            for msgs in folders.values { totalMessages += msgs.count }
        }
        var buf = [UInt8]()
        buf.reserveCapacity(max(1024, totalMessages * 220))
        buf.append(contentsOf: magic)
        appendUInt32(&buf, version)
        appendUInt32(&buf, UInt32(cache.count))

        for (accountID, folders) in cache {
            appendUUID(&buf, accountID)
            appendUInt32(&buf, UInt32(folders.count))
            for (mailbox, byUID) in folders {
                appendString(&buf, mailbox)
                appendUInt32(&buf, UInt32(byUID.count))
                for (uid, m) in byUID {
                    appendUInt32(&buf, uid)
                    buf.append(roleByte(m.role))
                    var flags: UInt8 = 0
                    if m.isRead { flags |= 1 << 0 }
                    if m.date != nil { flags |= 1 << 1 }
                    if m.toAddresses != nil { flags |= 1 << 2 }
                    if m.references != nil { flags |= 1 << 3 }
                    if m.inReplyTo != nil { flags |= 1 << 4 }
                    if m.threadMetadataVersion != nil { flags |= 1 << 5 }
                    if m.providerFlagged != nil { flags |= 1 << 6 }
                    if m.providerFlagged == true { flags |= 1 << 7 }
                    buf.append(flags)

                    var optFlags: UInt8 = 0
                    if m.listUnsubscribe != nil { optFlags |= 1 << 0 }
                    if m.listUnsubscribePost != nil { optFlags |= 1 << 1 }
                    if m.listID != nil { optFlags |= 1 << 2 }
                    if m.autoSubmitted != nil { optFlags |= 1 << 3 }
                    if m.precedence != nil { optFlags |= 1 << 4 }
                    if m.providerFlags != nil { optFlags |= 1 << 5 }
                    buf.append(optFlags)

                    if let date = m.date { appendDouble(&buf, date.timeIntervalSinceReferenceDate) }
                    if let v = m.threadMetadataVersion { appendInt32(&buf, Int32(v)) }
                    appendString(&buf, m.fromName)
                    appendString(&buf, m.fromAddr)
                    appendString(&buf, m.subject)
                    appendString(&buf, m.messageID)
                    appendString(&buf, m.preview)
                    if let s = m.toAddresses { appendString(&buf, s) }
                    if let s = m.references { appendString(&buf, s) }
                    if let s = m.inReplyTo { appendString(&buf, s) }
                    if let s = m.listUnsubscribe { appendString(&buf, s) }
                    if let s = m.listUnsubscribePost { appendString(&buf, s) }
                    if let s = m.listID { appendString(&buf, s) }
                    if let s = m.autoSubmitted { appendString(&buf, s) }
                    if let s = m.precedence { appendString(&buf, s) }
                    if let flags = m.providerFlags { appendString(&buf, flags.sorted().joined(separator: " ")) }
                }
            }
        }
        return Data(buf)
    }

    static func decode(_ data: Data, allowedAccounts: Set<UUID>? = nil) -> [UUID: [String: [UInt32: MailMessage]]]? {
        return data.withUnsafeBytes { raw -> [UUID: [String: [UInt32: MailMessage]]]? in
            guard raw.count >= 12 else { return nil }
            let ptr = raw.bindMemory(to: UInt8.self)
            guard ptr[0] == magic[0], ptr[1] == magic[1], ptr[2] == magic[2], ptr[3] == magic[3] else { return nil }
            var off = 4
            guard let ver = readUInt32(ptr, &off), (ver == 1 || ver == version) else { return nil }
            guard let accountCount = readUInt32(ptr, &off), accountCount <= 1000 else { return nil }
            var result: [UUID: [String: [UInt32: MailMessage]]] = [:]
            result.reserveCapacity(Int(accountCount))

            for _ in 0..<accountCount {
                guard let accountID = readUUID(ptr, &off),
                      let folderCount = readUInt32(ptr, &off), folderCount <= 100_000 else { return nil }
                let keepAccount = allowedAccounts?.contains(accountID) ?? true
                var folders: [String: [UInt32: MailMessage]] = [:]
                if keepAccount { folders.reserveCapacity(Int(folderCount)) }
                for _ in 0..<folderCount {
                    guard let mailbox = readString(ptr, &off),
                          let msgCount = readUInt32(ptr, &off), msgCount <= 5_000_000 else { return nil }
                    var byUID: [UInt32: MailMessage] = [:]
                    if keepAccount { byUID.reserveCapacity(Int(msgCount)) }
                    for _ in 0..<msgCount {
                        guard let uid = readUInt32(ptr, &off),
                              off + 3 <= ptr.count else { return nil }
                        let role = byteToRole(ptr[off]); off += 1
                        let flags = ptr[off]; off += 1
                        let optFlags = ptr[off]; off += 1

                        let isRead = (flags & (1 << 0)) != 0
                        let date: Date?
                        if (flags & (1 << 1)) != 0 {
                            guard let ts = readDouble(ptr, &off) else { return nil }
                            date = Date(timeIntervalSinceReferenceDate: ts)
                        } else { date = nil }
                        let threadVer: Int?
                        if (flags & (1 << 5)) != 0 {
                            guard let v = readInt32(ptr, &off) else { return nil }
                            threadVer = Int(v)
                        } else { threadVer = nil }
                        let providerFlagged: Bool? = (flags & (1 << 6)) != 0 ? ((flags & (1 << 7)) != 0) : nil

                        guard let fromName = readString(ptr, &off),
                              let fromAddr = readString(ptr, &off),
                              let subject = readString(ptr, &off),
                              let messageID = readString(ptr, &off),
                              let preview = readString(ptr, &off) else { return nil }
                        let toAddresses: String? = (flags & (1 << 2)) != 0 ? readString(ptr, &off) : nil
                        let references: String? = (flags & (1 << 3)) != 0 ? readString(ptr, &off) : nil
                        let inReplyTo: String? = (flags & (1 << 4)) != 0 ? readString(ptr, &off) : nil
                        let listUnsubscribe: String? = (optFlags & (1 << 0)) != 0 ? readString(ptr, &off) : nil
                        let listUnsubscribePost: String? = (optFlags & (1 << 1)) != 0 ? readString(ptr, &off) : nil
                        let listID: String? = (optFlags & (1 << 2)) != 0 ? readString(ptr, &off) : nil
                        let autoSubmitted: String? = (optFlags & (1 << 3)) != 0 ? readString(ptr, &off) : nil
                        let precedence: String? = (optFlags & (1 << 4)) != 0 ? readString(ptr, &off) : nil
                        var providerFlags: Set<String>?
                        if ver >= 2, (optFlags & (1 << 5)) != 0 {
                            guard let value = readString(ptr, &off) else { return nil }
                            providerFlags = Set(value.split(separator: " ").map(String.init))
                        }

                        if keepAccount {
                            byUID[uid] = MailMessage(
                                accountID: accountID, uid: uid, mailbox: mailbox, role: role,
                                fromName: fromName, fromAddr: fromAddr, subject: subject, date: date,
                                isRead: isRead, messageID: messageID, preview: preview,
                                toAddresses: toAddresses, references: references, inReplyTo: inReplyTo,
                                threadMetadataVersion: threadVer, listUnsubscribe: listUnsubscribe,
                                listUnsubscribePost: listUnsubscribePost, listID: listID,
                                autoSubmitted: autoSubmitted, precedence: precedence,
                                providerFlagged: providerFlagged, providerFlags: providerFlags
                            )
                        }
                    }
                    if keepAccount { folders[mailbox] = byUID }
                }
                if keepAccount { result[accountID] = folders }
            }
            return result
        }
    }

    @inline(__always) private static func roleByte(_ r: FolderRole) -> UInt8 {
        switch r {
        case .inbox: return 0; case .drafts: return 1; case .sent: return 2
        case .archive: return 3; case .junk: return 4; case .trash: return 5; case .other: return 6
        }
    }
    @inline(__always) private static func byteToRole(_ b: UInt8) -> FolderRole {
        switch b {
        case 0: return .inbox; case 1: return .drafts; case 2: return .sent
        case 3: return .archive; case 4: return .junk; case 5: return .trash; default: return .other
        }
    }
    @inline(__always) private static func appendUInt32(_ buf: inout [UInt8], _ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { buf.append(contentsOf: $0) }
    }
    @inline(__always) private static func appendInt32(_ buf: inout [UInt8], _ v: Int32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { buf.append(contentsOf: $0) }
    }
    @inline(__always) private static func appendDouble(_ buf: inout [UInt8], _ v: Double) {
        var le = v.bitPattern.littleEndian
        withUnsafeBytes(of: &le) { buf.append(contentsOf: $0) }
    }
    @inline(__always) private static func appendUUID(_ buf: inout [UInt8], _ u: UUID) {
        withUnsafeBytes(of: u.uuid) { buf.append(contentsOf: $0) }
    }
    @inline(__always) private static func appendString(_ buf: inout [UInt8], _ s: String) {
        let utf8 = s.utf8
        appendUInt32(&buf, UInt32(utf8.count))
        buf.append(contentsOf: utf8)
    }
    @inline(__always) private static func readUInt32(_ ptr: UnsafeBufferPointer<UInt8>, _ off: inout Int) -> UInt32? {
        guard off >= 0, off <= ptr.count - 4, let base = ptr.baseAddress else { return nil }
        var v: UInt32 = 0
        withUnsafeMutableBytes(of: &v) { dst in
            dst.copyBytes(from: UnsafeBufferPointer(start: base + off, count: 4))
        }
        off += 4
        return UInt32(littleEndian: v)
    }
    @inline(__always) private static func readInt32(_ ptr: UnsafeBufferPointer<UInt8>, _ off: inout Int) -> Int32? {
        readUInt32(ptr, &off).map { Int32(bitPattern: $0) }
    }
    @inline(__always) private static func readDouble(_ ptr: UnsafeBufferPointer<UInt8>, _ off: inout Int) -> Double? {
        guard off >= 0, off <= ptr.count - 8, let base = ptr.baseAddress else { return nil }
        var bits: UInt64 = 0
        withUnsafeMutableBytes(of: &bits) { dst in
            dst.copyBytes(from: UnsafeBufferPointer(start: base + off, count: 8))
        }
        off += 8
        return Double(bitPattern: UInt64(littleEndian: bits))
    }
    @inline(__always) private static func readUUID(_ ptr: UnsafeBufferPointer<UInt8>, _ off: inout Int) -> UUID? {
        guard off >= 0, off <= ptr.count - 16, let base = ptr.baseAddress else { return nil }
        var bytes: uuid_t = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
        withUnsafeMutableBytes(of: &bytes) { dst in
            dst.copyBytes(from: UnsafeBufferPointer(start: base + off, count: 16))
        }
        off += 16
        return UUID(uuid: bytes)
    }
    @inline(__always) private static func readString(_ ptr: UnsafeBufferPointer<UInt8>, _ off: inout Int) -> String? {
        guard let len = readUInt32(ptr, &off) else { return nil }
        let n = Int(len)
        guard off >= 0, n <= ptr.count - off else { return nil }
        if n == 0 { return "" }
        guard let base = ptr.baseAddress else { return nil }
        let slice = UnsafeBufferPointer(start: base + off, count: n)
        off += n
        return String(decoding: slice, as: UTF8.self)
    }
}
