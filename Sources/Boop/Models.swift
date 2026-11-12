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
        insecureTLS = s.insecureTLS; trashFolder = s.trash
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
    var action: MailRuleAction = .archive

    var needsBody: Bool { !bodyContains.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func matchesHeaders(_ message: MailMessage) -> Bool {
        guard enabled, accountID.isEmpty || accountID == message.accountID.uuidString else { return false }
        let sender = senderContains.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = subjectContains.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sender.isEmpty || !subject.isEmpty || needsBody else { return false }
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
    var isRead: Bool
    var messageID: String
    var preview: String
    var toAddresses: String? = nil
    var references: String? = nil
    var inReplyTo: String? = nil
    var threadMetadataVersion: Int? = nil
    var listUnsubscribe: String? = nil
    var listUnsubscribePost: String? = nil
    var listID: String? = nil
    var sender: String { fromName.isEmpty ? fromAddr : fromName }
    /// Fast local tab classification. It uses message headers and text already
    /// downloaded to this Mac; it never changes server labels or folder state.
    var smartCategory: MailCategory {
        let haystack = "\(fromAddr) \(sender) \(subject) \(preview)".lowercased()
        let hasUnsubscribe = !(listUnsubscribe?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let promotionSignals = ["newsletter", "marketing", "promotion", "promo", "special offer", "sale", "discount", "coupon", "deal of the", "save up to"]
        let updateSignals = ["no-reply", "noreply", "notification", "security alert", "verification code", "receipt", "order confirmation", "shipping update", "delivery status", "weekly digest", "account update", "statement"]
        let transactionalSignals = ["verification code", "security alert", "receipt", "order confirmation", "shipping update", "delivery status", "account update", "statement", "password reset", "one-time", "one time"]
        if transactionalSignals.contains(where: haystack.contains) { return .updates }
        if hasUnsubscribe || promotionSignals.contains(where: haystack.contains) { return .promotions }
        if updateSignals.contains(where: haystack.contains) { return .updates }
        return .primary
    }
    var priority: MailPriority {
        smartCategory == .promotions ? .other : .important
    }
    var threadKey: String {
        let source = references?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let first = source.split(whereSeparator: { $0.isWhitespace }).first.map(String.init)
        let parent = inReplyTo?.trimmingCharacters(in: .whitespacesAndNewlines)
        let own = messageID.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = first ?? (parent?.isEmpty == false ? parent : nil) ?? (own.isEmpty ? id : own)
        return "\(accountID.uuidString)|\(key.lowercased())"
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

    var id: String {
        let normalizedListID = listID?.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\r\n")).lowercased()
        let normalizedAddress = fromAddr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let identity = normalizedListID.flatMap { $0.isEmpty ? nil : $0 }
            ?? (normalizedAddress.isEmpty ? unsubscribeURIs.first?.lowercased() : "sender:\(normalizedAddress)")
            ?? sender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data("\(accountID.uuidString.lowercased())|\(identity)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    var unsubscribeURIs: [String] {
        guard let regex = try? NSRegularExpression(pattern: #"<([^<>]+)>"#) else { return [] }
        let range = NSRange(listUnsubscribe.startIndex..., in: listUnsubscribe)
        return regex.matches(in: listUnsubscribe, range: range).compactMap { match in
            guard let capture = Range(match.range(at: 1), in: listUnsubscribe) else { return nil }
            let value = String(listUnsubscribe[capture]).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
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

struct OutgoingAttachment: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var data: Data
}

struct Draft {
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
