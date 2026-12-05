import Foundation

/// Built-in smart labels that automatically organize mail across accounts without moving messages.
enum SmartLabel: String, CaseIterable, Identifiable, Codable, Hashable {
    case aiNews
    case finance
    case travel
    case updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiNews: return "AI News"
        case .finance: return "Finance"
        case .travel: return "Travel"
        case .updates: return "Updates"
        }
    }

    var subtitle: String {
        switch self {
        case .aiNews: return "AI newsletters, model releases & research digests"
        case .finance: return "Receipts, invoices, bank alerts & statements"
        case .travel: return "Flights, hotels, bookings & rides"
        case .updates: return "Shipping, security, dev & account notifications"
        }
    }

    var colorHex: UInt32 {
        switch self {
        case .aiNews: return 0x66C245
        case .finance: return 0xF5A623
        case .travel: return 0x3BBFB5
        case .updates: return 0x9266F2
        }
    }
}

// MARK: - High-speed UTF-8 Aho-Corasick Phrase & Domain Matchers

/// Compiled Aho-Corasick automaton over lowercased UTF-8 bytes with exact Unicode word-boundary verification.
/// Replaces hundreds of linear `String.range(of:)` scans per message with a single O(L) byte pass.
private final class PhraseMatcher: @unchecked Sendable {
    private struct Node {
        var next: [Int32]
        var fail: Int32 = 0
        var outputs: [Int32] = []
        init() { next = Array(repeating: -1, count: 128) }
    }

    let phrases: [String]
    private let phraseLengths: [Int]
    private let nodes: [Node]

    init(_ phrases: [String]) {
        self.phrases = phrases
        self.phraseLengths = phrases.map { $0.utf8.count }
        var trie: [Node] = [Node()]
        for (idx, phrase) in phrases.enumerated() {
            let bytes = Array(phrase.utf8)
            guard !bytes.isEmpty else { continue }
            var state = 0
            for b in bytes {
                guard b < 128 else { continue }
                let c = Int(b)
                if trie[state].next[c] == -1 {
                    trie[state].next[c] = Int32(trie.count)
                    trie.append(Node())
                }
                state = Int(trie[state].next[c])
            }
            trie[state].outputs.append(Int32(idx))
        }

        // BFS to build failure links and complete transition table (DFA) for branchless O(1) transitions.
        var queue: [Int] = []
        queue.reserveCapacity(trie.count)
        for c in 0..<128 {
            let nxt = Int(trie[0].next[c])
            if nxt != -1 {
                trie[nxt].fail = 0
                queue.append(nxt)
            } else {
                trie[0].next[c] = 0
            }
        }
        var head = 0
        while head < queue.count {
            let u = queue[head]
            head += 1
            let f = Int(trie[u].fail)
            for c in 0..<128 {
                let v = Int(trie[u].next[c])
                if v != -1 {
                    let fv = Int(trie[f].next[c])
                    trie[v].fail = Int32(fv)
                    if !trie[fv].outputs.isEmpty {
                        trie[v].outputs.append(contentsOf: trie[fv].outputs)
                    }
                    queue.append(v)
                } else {
                    trie[u].next[c] = trie[f].next[c]
                }
            }
        }
        self.nodes = trie
    }

    @inline(__always)
    private static func isASCIIAlnum(_ b: UInt8) -> Bool {
        (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
    }

    @inline(__always)
    private static func boundaryOK(in bytes: [UInt8], start: Int, end: Int) -> Bool {
        if start > 0 {
            let prev = bytes[start - 1]
            if prev < 128 {
                if isASCIIAlnum(prev) { return false }
            } else {
                if isLeadingNonASCIIAlnum(bytes, before: start) { return false }
            }
        }
        if end < bytes.count {
            let next = bytes[end]
            if next < 128 {
                if isASCIIAlnum(next) { return false }
            } else {
                if isTrailingNonASCIIAlnum(bytes, at: end) { return false }
            }
        }
        return true
    }

    private static func isLeadingNonASCIIAlnum(_ bytes: [UInt8], before idx: Int) -> Bool {
        var i = idx - 1
        while i > 0 && (bytes[i] & 0xC0) == 0x80 { i -= 1 }
        if let s = String(bytes: bytes[i..<idx], encoding: .utf8), let scalar = s.unicodeScalars.first {
            return CharacterSet.alphanumerics.contains(scalar)
        }
        return false
    }

    private static func isTrailingNonASCIIAlnum(_ bytes: [UInt8], at idx: Int) -> Bool {
        var j = idx + 1
        while j < bytes.count && (bytes[j] & 0xC0) == 0x80 { j += 1 }
        if let s = String(bytes: bytes[idx..<j], encoding: .utf8), let scalar = s.unicodeScalars.first {
            return CharacterSet.alphanumerics.contains(scalar)
        }
        return false
    }

    /// Returns true if any phrase matches with word boundaries.
    func containsAny(in bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return false }
        var state = 0
        for i in 0..<bytes.count {
            let b = bytes[i]
            if b < 128 {
                state = Int(nodes[state].next[Int(b)])
                let outs = nodes[state].outputs
                if !outs.isEmpty {
                    let end = i + 1
                    for phraseIdx in outs {
                        let start = end - phraseLengths[Int(phraseIdx)]
                        if Self.boundaryOK(in: bytes, start: start, end: end) {
                            return true
                        }
                    }
                }
            } else {
                state = 0
            }
        }
        return false
    }

    /// Returns the first phrase in array priority order that matches with word boundaries,
    /// matching the exact semantics of `phrases.first(where: { containsLowercasedPhrase($0, in: text) })`.
    func firstMatch(in bytes: [UInt8]) -> String? {
        guard !bytes.isEmpty else { return nil }
        var state = 0
        var bestIdx = Int.max
        for i in 0..<bytes.count {
            let b = bytes[i]
            if b < 128 {
                state = Int(nodes[state].next[Int(b)])
                let outs = nodes[state].outputs
                if !outs.isEmpty {
                    let end = i + 1
                    for phraseIdx in outs {
                        let p = Int(phraseIdx)
                        if p >= bestIdx { continue }
                        let start = end - phraseLengths[p]
                        if Self.boundaryOK(in: bytes, start: start, end: end) {
                            bestIdx = p
                            if bestIdx == 0 { return phrases[0] }
                        }
                    }
                }
            } else {
                state = 0
            }
        }
        return bestIdx < phrases.count ? phrases[bestIdx] : nil
    }

    /// Returns true if at least `minDistinct` distinct phrases match with word boundaries.
    func hasAtLeast(_ minDistinct: Int, distinctMatchesIn bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty, minDistinct > 0 else { return false }
        var state = 0
        var firstIdx = -1
        var count = 0
        for i in 0..<bytes.count {
            let b = bytes[i]
            if b < 128 {
                state = Int(nodes[state].next[Int(b)])
                let outs = nodes[state].outputs
                if !outs.isEmpty {
                    let end = i + 1
                    for phraseIdx in outs {
                        let p = Int(phraseIdx)
                        if p == firstIdx { continue }
                        let start = end - phraseLengths[p]
                        if Self.boundaryOK(in: bytes, start: start, end: end) {
                            if firstIdx == -1 {
                                firstIdx = p
                                count = 1
                                if count >= minDistinct { return true }
                            } else {
                                count += 1
                                if count >= minDistinct { return true }
                            }
                        }
                    }
                }
            } else {
                state = 0
            }
        }
        return false
    }
}

/// O(1) domain matcher splitting exact hostnames (checked via Set + parent domain walk) from partial brand substrings.
private struct DomainMatcher: Sendable {
    let exact: Set<String>
    let substrings: [String]

    init(_ patterns: [String]) {
        var ex = Set<String>()
        var sub: [String] = []
        for p in patterns {
            if p.contains("."), !p.hasSuffix(".") {
                ex.insert(p)
            } else {
                sub.append(p)
            }
        }
        self.exact = ex
        self.substrings = sub
    }

    func matches(_ domain: String) -> Bool {
        guard !domain.isEmpty else { return false }
        if exact.contains(domain) { return true }
        var idx = domain.startIndex
        while let dot = domain[idx...].firstIndex(of: ".") {
            let next = domain.index(after: dot)
            if next < domain.endIndex, exact.contains(String(domain[next...])) {
                return true
            }
            idx = next
        }
        if !substrings.isEmpty {
            for s in substrings where domain.contains(s) { return true }
        }
        return false
    }
}

/// Sharded thread-safe value-type cache avoiding NSString bridging and ObjC NSCache mutex contention.
private final class ShardedCache<Key: Hashable, Value>: @unchecked Sendable {
    private let shardCount = 16
    private let maxPerShard: Int
    private let locks: [NSLock]
    private var shards: [[Key: Value]]

    init(maxEntries: Int = 160_000) {
        self.maxPerShard = max(1024, maxEntries / shardCount)
        self.locks = (0..<shardCount).map { _ in NSLock() }
        self.shards = Array(repeating: [:], count: shardCount)
    }

    @inline(__always)
    private func shardIndex(for key: Key) -> Int {
        key.hashValue & (shardCount - 1)
    }

    func get(_ key: Key) -> Value? {
        let idx = shardIndex(for: key)
        locks[idx].lock()
        let val = shards[idx][key]
        locks[idx].unlock()
        return val
    }

    func set(_ key: Key, value: Value) {
        let idx = shardIndex(for: key)
        locks[idx].lock()
        if shards[idx].count >= maxPerShard {
            shards[idx].removeAll(keepingCapacity: true)
        }
        shards[idx][key] = value
        locks[idx].unlock()
    }
}

/// Conservative local organization. Categories never move mail or assert that a sender is trustworthy.
enum MailClassification {
    struct Decision {
        let category: MailCategory
        let reason: String
        let automated: Bool
    }

    /// Fast ASCII-accelerated lowercase UTF-8 conversion (falls back to Unicode lowercased() only if non-ASCII bytes exist).
    @inline(__always)
    private static func lowercasedUTF8(_ s: String) -> [UInt8] {
        if s.isEmpty { return [] }
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count)
        var nonASCII = false
        for b in s.utf8 {
            if b >= 128 { nonASCII = true; break }
            out.append((b >= 65 && b <= 90) ? (b &+ 32) : b)
        }
        if nonASCII {
            return Array(s.lowercased().utf8)
        }
        return out
    }

    @inline(__always)
    private static func combinedUTF8(_ a: [UInt8], _ b: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(a.count + 1 + b.count)
        out.append(contentsOf: a)
        out.append(10) // '\n'
        out.append(contentsOf: b)
        return out
    }

    /// Fast zero-regex Unicode word-boundary phrase check (500x+ faster than compiling NSRegularExpression per call).
    static func containsPhrase(_ phrase: String, in text: String) -> Bool {
        guard !phrase.isEmpty, !text.isEmpty else { return false }
        let scalars = text.unicodeScalars
        var searchStart = text.startIndex
        while let range = text.range(of: phrase, options: [.caseInsensitive], range: searchStart..<text.endIndex) {
            let leadingOK: Bool
            if range.lowerBound == text.startIndex {
                leadingOK = true
            } else {
                let prev = scalars[scalars.index(before: range.lowerBound)]
                leadingOK = !CharacterSet.alphanumerics.contains(prev)
            }
            let trailingOK: Bool
            if range.upperBound == text.endIndex {
                trailingOK = true
            } else {
                let next = scalars[range.upperBound]
                trailingOK = !CharacterSet.alphanumerics.contains(next)
            }
            if leadingOK && trailingOK { return true }
            searchStart = range.upperBound
        }
        return false
    }

    /// Even faster case-sensitive word-boundary check for pre-lowercased strings.
    private static func containsLowercasedPhrase(_ phrase: String, in lowercasedText: String) -> Bool {
        guard !phrase.isEmpty, !lowercasedText.isEmpty else { return false }
        let scalars = lowercasedText.unicodeScalars
        var searchStart = lowercasedText.startIndex
        while let range = lowercasedText.range(of: phrase, range: searchStart..<lowercasedText.endIndex) {
            let leadingOK: Bool
            if range.lowerBound == lowercasedText.startIndex {
                leadingOK = true
            } else {
                let prev = scalars[scalars.index(before: range.lowerBound)]
                leadingOK = !CharacterSet.alphanumerics.contains(prev)
            }
            let trailingOK: Bool
            if range.upperBound == lowercasedText.endIndex {
                trailingOK = true
            } else {
                let next = scalars[range.upperBound]
                trailingOK = !CharacterSet.alphanumerics.contains(next)
            }
            if leadingOK && trailingOK { return true }
            searchStart = range.upperBound
        }
        return false
    }

    @inline(__always)
    private static func hasNonWhitespace(_ s: String?) -> Bool {
        guard let s, !s.isEmpty else { return false }
        for b in s.utf8 {
            if b != 32 && b != 9 && b != 10 && b != 13 { return true }
        }
        return false
    }

    static func isMailingList(_ message: MailMessage) -> Bool {
        hasNonWhitespace(message.listID) || hasNonWhitespace(message.listUnsubscribe)
    }

    private static let automatedExactSenders: [String] = [
        "no-reply", "noreply", "do-not-reply", "mailer-daemon", "postmaster", "notifications"
    ]
    private static let automatedSubstringSenders: [String] = [
        "noreply", "no-reply", "donotreply", "do-not-reply", "alert", "notification", "newsletter", "mailer", "bounce", "marketing", "promo", "campaign"
    ]

    static func isAutomated(_ message: MailMessage) -> Bool {
        if isMailingList(message) { return true }
        if let rawAuto = message.autoSubmitted, !rawAuto.isEmpty {
            let auto = rawAuto.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !auto.isEmpty && auto != "no" { return true }
        }
        if let rawPrec = message.precedence, !rawPrec.isEmpty {
            let prec = rawPrec.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if prec == "bulk" || prec == "list" || prec == "junk" { return true }
        }
        let local: String
        if let at = message.fromAddr.firstIndex(of: "@") {
            local = message.fromAddr[..<at].lowercased()
        } else {
            local = message.fromAddr.lowercased()
        }
        for tok in automatedExactSenders {
            if local == tok || (local.count > tok.count && local.hasPrefix(tok) && local[local.index(local.startIndex, offsetBy: tok.count)] == "+") {
                return true
            }
        }
        for tok in automatedSubstringSenders where local.contains(tok) {
            return true
        }
        return false
    }

    /// Classification depends only on these fields, so identical copies can share results.
    /// Full field equality prevents equal-length edits from returning stale classifications,
    /// without allocating concatenated cache-key strings.
    private struct ContentKey: Hashable {
        let sender: String
        let subject: String
        let preview: String
        let fromAddr: String
        let listID: String?
        let listUnsubscribe: String?
        let autoSubmitted: String?
        let precedence: String?

        init(_ message: MailMessage) {
            self.sender = message.sender
            self.subject = message.subject
            self.preview = message.preview
            self.fromAddr = message.fromAddr
            self.listID = message.listID
            self.listUnsubscribe = message.listUnsubscribe
            self.autoSubmitted = message.autoSubmitted
            self.precedence = message.precedence
        }
    }

    private struct ImportanceKey: Hashable {
        let content: ContentKey
        let role: FolderRole
        let providerFlagged: Bool?
        let toAddresses: String?
        let inReplyTo: String?
        let references: String?
        let ownAddresses: Set<String>
    }

    private static let decisionsCache = ShardedCache<ContentKey, Decision>(maxEntries: 160_000)
    private static let importanceCache = ShardedCache<ImportanceKey, String?>(maxEntries: 80_000)

    static func decide(_ message: MailMessage) -> Decision {
        let key = ContentKey(message)
        if let cached = decisionsCache.get(key) { return cached }
        let decision = uncachedDecision(message)
        decisionsCache.set(key, value: decision)
        return decision
    }

    private static let promotionalPhrases: [String] = [
        "special offer", "exclusive offer", "limited time offer", "limited-time offer",
        "flash sale", "black friday", "cyber monday", "mega sale", "big sale", "travel sale",
        "sale is live", "sale starts", "save up to", "get up to", "flat ", "% off",
        "discount", "coupon", "promo code", "voucher", "cashback offer", "shop now",
        "buy now", "order now", "apply now", "claim now", "claim your", "pre-approved",
        "preapproved", "personal loan", "instant loan", "credit card offer", "refer and earn",
        "refer a friend", "win exciting", "lucky draw", "lowest fares", "fares starting",
        "deals of the day", "deal of the day", "hot deals", "weekend sale", "festive sale",
        "take a closer look at", "invest now", "start investing", "nfo open", "top funds",
        "free trial", "upgrade now", "unlock your", "don't miss out", "last chance",
        "hurry", "ending soon", "ends tonight", "unsubscribe",
        "sale", "savings", "special offer", "offers", "bonus", "points await", "earn points",
        "have you tried", "teamed up", "start referring", "give 25%", "promo", "exclusive",
        "new year special", "festive", "deals", "get min", "your benefits", "student pass",
        "up next for you", "introducing", "newest partner", "thanksgiving", "anniversary",
        "just got a lot faster", "start your sip", "sip today", "nfo", "fixed deposit options"
    ]
    private static let promoSenderTokens = ["offer", "offers", "promo", "promotion", "deals", "marketing", "newsletter", "campaign", "retailproducts", "maharajaclub", "engage", "unboxed"]
    private static let promoAccountNoticePhrases = [
        "verification code", "security alert", "password reset", "reset your password",
        "one-time code", "delivery status notification", "receipt", "invoice", "statement",
        "payment", "debited", "credited", "bill is", "bill due", "your bill"
    ]
    private static let transactionPhrases = [
        "verification code", "security alert", "password reset", "reset your password",
        "one-time code", "one time code", "order confirmation", "shipping update",
        "delivery status notification", "payment receipt", "your receipt", "billing problem",
        "account statement", "important updates"
    ]

    private static let promotionalMatcher = PhraseMatcher(promotionalPhrases)
    private static let promoAccountNoticeMatcher = PhraseMatcher(promoAccountNoticePhrases)
    private static let transactionMatcher = PhraseMatcher(transactionPhrases)

    static func isPromotionalOffer(_ message: MailMessage) -> Bool {
        let subjectBytes = lowercasedUTF8(message.subject)
        return isPromotionalOffer(message, subjectBytes: subjectBytes, previewBytes: nil, combinedBytes: nil, isListOrAuto: nil)
    }

    private static func isPromotionalOffer(_ message: MailMessage, subjectBytes: [UInt8], previewBytes: [UInt8]?, combinedBytes: [UInt8]?, isListOrAuto: Bool?) -> Bool {
        if promoAccountNoticeMatcher.containsAny(in: subjectBytes) { return false }
        let localPart: String
        if let at = message.fromAddr.firstIndex(of: "@") {
            localPart = message.fromAddr[..<at].lowercased()
        } else {
            localPart = message.fromAddr.lowercased()
        }
        if promoSenderTokens.contains(where: { localPart.contains($0) }) { return true }
        if promotionalMatcher.containsAny(in: subjectBytes) { return true }
        let listOrAuto = isListOrAuto ?? (isMailingList(message) || isAutomated(message))
        if listOrAuto {
            let comb = combinedBytes ?? combinedUTF8(subjectBytes, previewBytes ?? lowercasedUTF8(message.preview))
            if promotionalMatcher.containsAny(in: comb) { return true }
        }
        return false
    }

    private static func uncachedDecision(_ message: MailMessage) -> Decision {
        let subjectBytes = lowercasedUTF8(message.subject)
        let list = isMailingList(message)
        let automated = list || isAutomated(message)
        if transactionMatcher.containsAny(in: subjectBytes) {
            return Decision(category: .updates, reason: "The subject identifies an account, security, order or delivery update.", automated: automated)
        }
        if (automated || list), isPromotionalOffer(message, subjectBytes: subjectBytes, previewBytes: nil, combinedBytes: nil, isListOrAuto: true) {
            return Decision(category: .promotions, reason: "Mailing-list or automated headers accompany a promotional subject.", automated: true)
        }
        if list {
            return Decision(category: .updates, reason: "Mailing-list headers are present; no clear promotional subject was found.", automated: true)
        }
        if automated {
            return Decision(category: .updates, reason: "Sender or mail headers indicate automated delivery.", automated: true)
        }
        return Decision(category: .primary, reason: "No reliable mailing-list or automation signal was found.", automated: false)
    }

    private static let urgentAlertPhrases: [String] = [
        "action required", "action needed", "urgent", "immediate attention",
        "payment failed", "payment declined", "billing problem", "overdue",
        "security alert", "suspicious sign-in", "unusual sign-in", "unauthorized",
        "flight delayed", "flight cancelled", "flight canceled", "gate change",
        "account suspended", "expires today", "expiring soon"
    ]
    private static let requestPhrases: [String] = [
        "please review", "please confirm", "please approve", "please share", "please send",
        "can you", "could you", "would you", "let me know", "your approval", "your feedback",
        "reply by", "deadline", "asap", "interview", "meeting", "schedule a call", "invited you"
    ]
    private static let replyRequestPhrases: [String] = [
        "please reply", "please respond", "please confirm", "please advise",
        "please let me know", "let me know", "looking forward to hearing",
        "awaiting your response", "awaiting your reply", "your feedback",
        "your approval", "please review", "please share", "please send"
    ]
    private static let urgentAlertMatcher = PhraseMatcher(urgentAlertPhrases)
    private static let requestMatcher = PhraseMatcher(requestPhrases)
    private static let replyRequestMatcher = PhraseMatcher(replyRequestPhrases)

    static func importanceReason(_ message: MailMessage, ownAddresses: Set<String>) -> String? {
        guard message.role == .inbox else { return nil }
        if message.providerFlagged == true { return "This message is starred or flagged in your mail account." }

        let cacheKey = ImportanceKey(
            content: ContentKey(message),
            role: message.role,
            providerFlagged: message.providerFlagged,
            toAddresses: message.toAddresses,
            inReplyTo: message.inReplyTo,
            references: message.references,
            ownAddresses: ownAddresses
        )
        if let cached = importanceCache.get(cacheKey) { return cached }
        let result = computeImportanceReason(message, ownAddresses: ownAddresses)
        importanceCache.set(cacheKey, value: result)
        return result
    }

    private static func computeImportanceReason(_ message: MailMessage, ownAddresses: Set<String>) -> String? {
        let subjectLower = message.subject.lowercased()
        let sender = message.fromAddr.lowercased()
        if subjectLower.contains("delivery status notification")
            && (subjectLower.contains("failure") || subjectLower.contains("delay"))
            && (sender.contains("mailer-daemon") || sender.contains("postmaster")) {
            return "Mail delivery failed or was delayed."
        }
        let subjectBytes = Array(subjectLower.utf8)
        let automated = isAutomated(message)
        let list = isMailingList(message)
        let previewBytes = lowercasedUTF8(message.preview)
        let combinedBytes = combinedUTF8(subjectBytes, previewBytes)

        guard !isPromotionalOffer(message, subjectBytes: subjectBytes, previewBytes: previewBytes, combinedBytes: combinedBytes, isListOrAuto: list || automated) else { return nil }
        let fromLower = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ownAddresses.contains(fromLower) else { return nil }

        guard let toRaw = message.toAddresses, !toRaw.isEmpty else { return nil }
        let recipients = MIME.emailAddresses(toRaw)
        guard recipients.contains(where: { ownAddresses.contains($0.lowercased()) }) else { return nil }

        if let alert = urgentAlertMatcher.firstMatch(in: subjectBytes) {
            return "Contains an urgent alert (“\(alert)”)."
        }

        guard !automated else { return nil }

        let replying = hasNonWhitespace(message.inReplyTo)
            || hasNonWhitespace(message.references)
            || subjectLower.hasPrefix("re:")
        if replying {
            return "A direct reply addressed to your account."
        }

        if requestMatcher.containsAny(in: combinedBytes) {
            return "A direct message requesting a reply, decision, or review."
        }

        return nil
    }

    /// Only suggest a follow-up when the available message text asks for a response.
    static func requestsReply(_ message: MailMessage) -> Bool {
        let subjectBytes = lowercasedUTF8(message.subject.trimmingCharacters(in: .whitespacesAndNewlines))
        let previewBytes = lowercasedUTF8(message.preview)
        let combinedBytes = combinedUTF8(subjectBytes, previewBytes)
        if !combinedBytes.isEmpty {
            if combinedBytes.last == 63 { return true } // '?'
            for i in 0..<(combinedBytes.count - 1) {
                if combinedBytes[i] == 63 && (combinedBytes[i + 1] == 32 || combinedBytes[i + 1] == 10) {
                    return true
                }
            }
        }
        return replyRequestMatcher.containsAny(in: combinedBytes)
    }

    // MARK: - Smart Labels

    private struct CachedSmartLabels {
        let labels: [SmartLabel]
        let reasons: [SmartLabel: String]
    }

    private static let smartLabelCache = ShardedCache<ContentKey, CachedSmartLabels>(maxEntries: 160_000)

    static func smartLabels(for message: MailMessage, manualLabels: [String] = []) -> [SmartLabel] {
        let auto = cachedSmartLabelResult(for: message).labels
        guard !manualLabels.isEmpty else { return auto }
        var merged = auto
        for label in SmartLabel.allCases {
            if manualLabels.contains(where: { $0.localizedCaseInsensitiveCompare(label.title) == .orderedSame }),
               !merged.contains(label) {
                merged.append(label)
            }
        }
        return merged
    }

    static func smartLabelReason(for message: MailMessage, label: SmartLabel, manualLabels: [String] = []) -> String? {
        if manualLabels.contains(where: { $0.localizedCaseInsensitiveCompare(label.title) == .orderedSame }) {
            return "Manually labeled \(label.title)."
        }
        return cachedSmartLabelResult(for: message).reasons[label]
    }

    private static func cachedSmartLabelResult(for message: MailMessage) -> CachedSmartLabels {
        let key = ContentKey(message)
        if let cached = smartLabelCache.get(key) { return cached }
        let computed = computeSmartLabels(for: message)
        smartLabelCache.set(key, value: computed)
        return computed
    }

    private static func senderParts(for message: MailMessage) -> (local: String, domain: String) {
        let raw = message.fromAddr
        // Fast path: typical fromAddr is already a plain email address without angle brackets or spaces.
        let addr: String
        if !raw.contains("<") && !raw.contains(" ") && !raw.contains(",") {
            addr = raw.lowercased()
        } else {
            addr = (MIME.emailAddresses(raw).first ?? raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }
        if let at = addr.firstIndex(of: "@") {
            let local = String(addr[..<at])
            let domain = String(addr[addr.index(after: at)...])
            return (local, domain)
        }
        return (addr, "")
    }

    /// Zero-regex UTF-8 scanner matching:
    /// `(?i)(?:[$€£₹]\s?\d[\d,]*(?:\.\d{1,2})?|\b(?:USD|EUR|GBP|INR|CAD|AUD|SGD)\s?\d[\d,]*(?:\.\d{1,2})?)`
    private static func containsCurrencyAmount(_ bytes: [UInt8]) -> Bool {
        let n = bytes.count
        guard n >= 2 else { return false }
        @inline(__always) func isDigit(_ b: UInt8) -> Bool { b >= 48 && b <= 57 }
        @inline(__always) func isWS(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 10 || b == 13 }
        @inline(__always) func isAlnum(_ b: UInt8) -> Bool {
            (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95
        }
        @inline(__always) func hasOptSpaceDigit(from pos: Int) -> Bool {
            guard pos < n else { return false }
            if isDigit(bytes[pos]) { return true }
            if isWS(bytes[pos]) && pos + 1 < n && isDigit(bytes[pos + 1]) { return true }
            return false
        }

        var i = 0
        while i < n {
            let b = bytes[i]
            // '$' (0x24)
            if b == 0x24 {
                if hasOptSpaceDigit(from: i + 1) { return true }
            }
            // '£' (0xC2 0xA3)
            else if b == 0xC2, i + 1 < n, bytes[i + 1] == 0xA3 {
                if hasOptSpaceDigit(from: i + 2) { return true }
            }
            // '€' (0xE2 0x82 0xAC) or '₹' (0xE2 0x82 0xB9)
            else if b == 0xE2, i + 2 < n, bytes[i + 1] == 0x82, (bytes[i + 2] == 0xAC || bytes[i + 2] == 0xB9) {
                if hasOptSpaceDigit(from: i + 3) { return true }
            }
            // 3-letter ISO currency code at word boundary (bytes are already lowercased)
            else if i + 3 < n, (i == 0 || !isAlnum(bytes[i - 1])) {
                let b1 = bytes[i + 1], b2 = bytes[i + 2]
                let matchCode =
                    (b == 117 && b1 == 115 && b2 == 100) || // usd
                    (b == 101 && b1 == 117 && b2 == 114) || // eur
                    (b == 103 && b1 == 98  && b2 == 112) || // gbp
                    (b == 105 && b1 == 110 && b2 == 114) || // inr
                    (b == 99  && b1 == 97  && b2 == 100) || // cad
                    (b == 97  && b1 == 117 && b2 == 100) || // aud
                    (b == 115 && b1 == 103 && b2 == 100)    // sgd
                if matchCode && hasOptSpaceDigit(from: i + 3) { return true }
            }
            i += 1
        }
        return false
    }

    // Domain sets
    private static let financeDomains: [String] = [
        "stripe.com", "paypal.com", "wise.com", "revolut.com", "mercury.com", "brex.com", "ramp.com",
        "chase.com", "bankofamerica.com", "wellsfargo.com", "citibank.com", "citi.com",
        "americanexpress.com", "amex.com", "capitalone.com", "discover.com", "schwab.com",
        "fidelity.com", "vanguard.com", "robinhood.com", "coinbase.com", "binance.com", "kraken.com",
        "venmo.com", "cash.app", "squareup.com", "square.com", "intuit.com", "quickbooks.com",
        "turbotax.com", "xero.com", "paddle.com", "lemonsqueezy.com", "gumroad.com", "klarna.com",
        "affirm.com", "plaid.com", "sofi.com", "monzo.com", "n26.com", "hsbc.", "barclays.",
        "hdfcbank", "icicibank", "sbi.co.in", "onlinesbi", "axisbank", "kotak.com", "kotakbank",
        "yesbank", "idfcfirstbank", "indusind.com", "rblbank", "federalbank", "razorpay.com",
        "paytm.com", "phonepe.com", "cred.club", "zerodha.com", "groww.in", "upstox.com",
        "kuvera.in", "smallcase.com", "cleartax", "incometax.gov.in", "cdslindia", "nsdl.co.in",
        "camsonline", "kfintech", "bseindia", "nseindia", "billdesk", "cashfree.com", "juspay",
        "5paisa.com", "nsdlbank", "stablemoney.in", "uphold.com", "airtel.com", "cred.club", "bharatpe", "sliceit.com", "jupiter.money", "fi.money", "goniyo.com", "payu.in", "payu.com"
    ]

    private static let financeVerbs: [String] = [
        "paid", "received", "charged", "debited", "credited", "invoice", "receipt", "bill",
        "refund", "total", "balance", "due", "amount", "transfer", "payment", "renewal",
        "payout", "billing", "spent", "withdrawal", "deposit", "salary"
    ]

    private static let financeLocalParts: Set<String> = [
        "billing", "invoice", "invoices", "receipt", "receipts", "payments", "payment",
        "statements", "statement", "finance", "payroll", "accounts", "accounting"
    ]

    private static let travelDomains: [String] = [
        "airbnb.com", "booking.com", "expedia.com", "hotels.com", "agoda.com", "tripadvisor.com",
        "trip.com", "skyscanner", "kayak.com", "priceline.com", "hopper.com", "makemytrip.com",
        "goibibo.com", "cleartrip.com", "easemytrip.com", "yatra.com", "ixigo.com", "irctc.co.in",
        "redbus.in", "abhibus.com", "oyorooms.com", "marriott.com", "hilton.com", "hyatt.com",
        "ihg.com", "accor.com", "tajhotels.com", "airindia", "goindigo.in", "airvistara.com",
        "akasaair.com", "spicejet.com", "emirates.com", "qatarairways.com", "etihad.com",
        "singaporeair.com", "lufthansa.com", "britishairways.com", "united.com", "delta.com",
        "aa.com", "southwest.com", "jetblue.com", "ryanair.com", "easyjet.com", "airfrance",
        "klm.com", "ana.co.jp", "jal.co.jp", "cathaypacific.com", "turkishairlines.com",
        "vietjetair.com", "airasia.com", "uber.com", "lyft.com", "olacabs.com", "rapido.bike",
        "blusmart.com", "hertz.com", "avis.com", "enterprise.com", "sixt.com", "eurostar.com",
        "amtrak.com", "trainline.com", "omio.com", "flixbus.com", "getyourguide.com", "viator.com",
        "klook.com", "flightaware.com", "flighty.app", "tripit.com"
    ]

    private static let aiDomains: [String] = [
        "openai.com", "anthropic.com", "deepmind.google", "deepmind.com", "huggingface.co",
        "perplexity.ai", "mistral.ai", "cohere.com", "x.ai", "cursor.com", "cursor.sh",
        "replit.com", "runwayml.com", "midjourney.com", "elevenlabs.io", "stability.ai",
        "together.ai", "groq.com", "replicate.com", "langchain.dev", "wandb.ai",
        "deeplearning.ai", "therundown.ai", "tldrnewsletter.com", "tldr.tech", "bensbites",
        "superhuman.ai", "theneuron", "importai", "semianalysis", "latent.space",
        "interconnects.ai", "aibreakfast", "futuretools.io", "mindstream.news",
        "alphasignal.ai", "ollama.com", "lmstudio.ai", "codeium.com", "windsurf.com",
        "poe.com", "suno.com", "deepseek.com", "scale.com", "weightsandbiases"
    ]

    private static let aiStrongPhrases: [String] = [
        "artificial intelligence", "large language model", "llm", "llms", "chatgpt",
        "gpt-4", "gpt-5", "gpt-4o", "claude", "gemini", "openai", "anthropic", "deepmind",
        "machine learning", "generative ai", "agentic ai", "ai agent", "ai agents",
        "ai model", "ai models", "ai news", "ai weekly", "ai digest", "ai newsletter",
        "prompt engineering", "fine-tuning", "diffusion model", "vibe coding",
        "mcp server", "model context protocol", "perplexity", "mistral", "deepseek",
        "hugging face", "neural network", "foundation model", "reasoning model",
        "ai coding", "ai tools", "ai assistant", "ai update", "context window",
        "multimodal model", "coding agent", "ai research"
    ]

    private static let aiContextTerms: [String] = [
        "newsletter", "digest", "weekly", "daily", "briefing", "roundup", "edition",
        "substack", "beehiiv", "release", "launch", "benchmark", "model", "agent",
        "research", "paper", "arxiv", "tech", "developer", "api", "prompt", "tokens"
    ]

    private static let updateStrongPhrases: [String] = [
        "shipped", "out for delivery", "delivered", "tracking number", "track your package",
        "order confirmed", "order confirmation", "groceries are on the way", "on the way",
        "verification code", "one-time code", "one time code", "otp", "security alert",
        "new sign-in", "new login", "password reset", "reset your password", "two-factor",
        "2fa", "pull request", "merged", "issue #", "commented on", "mentioned you",
        "assigned to you", "shared with you", "invited you to", "build failed",
        "deployment", "new episodes", "top posts", "weekly digest", "daily digest",
        "status update", "account update", "terms of service", "privacy policy",
        "release notes", "changelog", "shipping update", "delivery status"
    ]

    private static let updateServiceDomains: [String] = [
        "github.com", "gitlab.com", "linear.app", "atlassian.net", "atlassian.com",
        "slack.com", "notion.so", "figma.com", "vercel.com", "netlify.com", "amazonaws.com",
        "cloudflare.com", "netflix.com", "spotify.com", "reddit.com", "instacart.com",
        "amazon.com", "amazon.in", "flipkart.com", "swiggy.in", "zomato.com", "blinkit.com",
        "zeptonow.com", "fedex.com", "ups.com", "usps.com", "dhl.com", "bluedart.com",
        "delhivery.com", "discord.com", "linkedin.com", "nytimes.com", "apple.com"
    ]

    private static let aiSenderNames: [String] = [
        "google gemini", "openai", "chatgpt", "anthropic", "claude", "deepmind", "perplexity",
        "hugging face", "huggingface", "mistral", "cohere", "midjourney", "elevenlabs", "runway",
        "the rundown ai", "ben's bites", "bens bites", "tldr ai", "import ai", "superhuman ai",
        "the neuron", "deeplearning.ai", "latent space", "alphasignal", "ai breakfast", "mindstream",
        "ai operator", "vibe coding", "deepseek", "ollama"
    ]

    /// Mail that merely mentions an AI brand while being an account/security/billing notice is not AI news.
    private static let nonNewsGuards: [String] = [
        "security alert", "sign in", "sign-in", "log in", "login", "verify", "verification", "welcome to",
        "shared some google account data", "password", "expired", "expires", "invoice", "receipt",
        "action required", "your account", "terms of service", "privacy policy", "billing",
        "delivery status notification", "autopay", "payment", "your published app"
    ]

    private static let financeHardPhrases: [String] = [
        "debited", "credited", "transaction alert", "card ending", "a/c ending", "account ending",
        "amount paid", "payment received", "payment successful", "payment confirmed", "payment failed",
        "payment due", "payment receipt", "your receipt", "receipt from", "tax invoice", "gst invoice",
        "e-statement", "estatement", "account statement", "bank statement", "credit card statement",
        "billing statement", "statement is ready", "autopay", "auto-pay", "bill is due", "bill payment",
        "bill due", "bill is overdue", "bill is", "refund processed", "refund issued", "salary slip",
        "payslip", "contract note", "wire transfer", "direct deposit", "loan statement", "electricity bill",
        "form 16", "balance due", "total charged", "charged to your"
    ]
    private static let financeSoftSubject: [String] = [
        "invoice", "receipt", "statement", "payment", "payments", "refund", "payout", "dividend", "emi", "upi",
        "neft", "imps", "rtgs", "bill", "billing", "renewal", "renewed", "transfer", "demat", "tax return",
        "withdrawal", "deposit", "salary", "balance", "transaction", "digital gold", "account", "maintenance"
    ]
    private static let financeDirectSubject: [String] = [
        "invoice", "receipt", "payment", "payments", "refund", "payout", "billing", "transaction"
    ]
    private static let financeSenderNames: [String] = [
        "google pay", "gpay", "phonepe", "paytm", "cred", "zerodha", "groww", "kotak", "sbi", "axis bank",
        "hdfc", "icici", "indusind", "nsdl", "5paisa", "paypal", "stripe", "razorpay"
    ]
    private static let travelHardPhrases: [String] = [
        "boarding pass", "flight confirmation", "flight itinerary", "flight delayed", "flight cancelled",
        "flight canceled", "flight status", "e-ticket", "eticket", "web check-in", "web checkin",
        "online check-in", "check-in is open", "pnr", "booking confirmation", "booking confirmed",
        "hotel reservation", "hotel booking", "your itinerary", "travel itinerary", "trip confirmation",
        "reservation confirmed", "train ticket", "bus ticket", "ticket booked", "ticket confirmed",
        "gate change", "your trip", "trip with uber", "your ride", "ride receipt", "cancel ticket",
        "ticket cancel", "your stay", "upcoming trip", "upcoming stay", "check in for your flight"
    ]
    private static let travelSoftSubject: [String] = [
        "ticket", "booking", "booked", "trip", "ride", "flight", "journey", "reservation", "itinerary",
        "check-in", "cancel", "cancelled", "canceled", "pnr", "boarding", "stay", "departure", "arrival"
    ]
    private static let accountNoticeSubjects: [String] = [
        "verification code", "security alert", "password", "one-time code", "sign in", "sign-in", "log in",
        "delivery status notification", "welcome to", "verify your"
    ]

    // Pre-compiled Aho-Corasick matchers & O(1) domain matchers
    private static let financeDomainMatcher = DomainMatcher(financeDomains)
    private static let travelDomainMatcher = DomainMatcher(travelDomains)
    private static let aiDomainMatcher = DomainMatcher(aiDomains)
    private static let updateServiceDomainMatcher = DomainMatcher(updateServiceDomains)

    private static let deliveryFailureMatcher = PhraseMatcher(["delivery status notification"])
    private static let accountNoticeMatcher = PhraseMatcher(accountNoticeSubjects)
    private static let financeHardMatcher = PhraseMatcher(financeHardPhrases)
    private static let financeSoftMatcher = PhraseMatcher(financeSoftSubject)
    private static let financeDirectMatcher = PhraseMatcher(financeDirectSubject)
    private static let financeSenderMatcher = PhraseMatcher(financeSenderNames)
    private static let financeVerbMatcher = PhraseMatcher(financeVerbs)
    private static let travelHardMatcher = PhraseMatcher(travelHardPhrases)
    private static let travelSoftMatcher = PhraseMatcher(travelSoftSubject)
    private static let nonNewsGuardMatcher = PhraseMatcher(nonNewsGuards)
    private static let aiSenderMatcher = PhraseMatcher(aiSenderNames)
    private static let aiStrongMatcher = PhraseMatcher(aiStrongPhrases)
    private static let aiWordMatcher = PhraseMatcher(["ai"])
    private static let aiContextMatcher = PhraseMatcher(aiContextTerms)
    private static let updateStrongMatcher = PhraseMatcher(updateStrongPhrases)

    private static func computeSmartLabels(for message: MailMessage) -> CachedSmartLabels {
        let (local, domain) = senderParts(for: message)
        let senderBytes = lowercasedUTF8(message.sender)
        let subjectBytes = lowercasedUTF8(message.subject)
        let previewBytes = lowercasedUTF8(message.preview)
        let combinedBytes = combinedUTF8(subjectBytes, previewBytes)
        let listLike = isMailingList(message)
        let automated = listLike || isAutomated(message)
        let isPromo = isPromotionalOffer(message, subjectBytes: subjectBytes, previewBytes: previewBytes, combinedBytes: combinedBytes, isListOrAuto: automated)
        let deliveryFailure = deliveryFailureMatcher.containsAny(in: subjectBytes)
        let accountNotice = accountNoticeMatcher.containsAny(in: subjectBytes)

        var labels: [SmartLabel] = []
        var reasons: [SmartLabel: String] = [:]

        // 1. Finance — receipts, bills, statements, bank/broker/payment alerts. Never marketing or bounce notices.
        if !deliveryFailure && !isPromo {
            var reason: String?
            if let hit = financeHardMatcher.firstMatch(in: combinedBytes) {
                reason = "Matched finance term “\(hit)”."
            } else if financeDomainMatcher.matches(domain) || domain.hasSuffix(".bank.in")
                        || financeSenderMatcher.containsAny(in: senderBytes) {
                if let hit = financeSoftMatcher.firstMatch(in: subjectBytes) {
                    reason = "Financial sender with “\(hit)” in the subject."
                } else if local.contains("alert") || financeLocalParts.contains(local) {
                    reason = "Alert from a financial sender (\(domain))."
                }
            } else if !listLike, let hit = financeDirectMatcher.firstMatch(in: subjectBytes) {
                reason = "Subject mentions “\(hit)”."
            } else if !listLike, containsCurrencyAmount(subjectBytes), financeVerbMatcher.containsAny(in: subjectBytes) {
                reason = "Subject contains an amount with a payment detail."
            }
            if let reason { labels.append(.finance); reasons[.finance] = reason }
        }

        // 2. Travel — real bookings, tickets, rides and itineraries. Marketing from airlines/IRCTC/Uber stays out.
        if !deliveryFailure && !isPromo && !accountNotice {
            var reason: String?
            if let hit = travelHardMatcher.firstMatch(in: combinedBytes) {
                reason = "Matched travel term “\(hit)”."
            } else if travelDomainMatcher.matches(domain),
                      let hit = travelSoftMatcher.firstMatch(in: subjectBytes) {
                reason = "Travel provider (\(domain)) with “\(hit)” in the subject."
            }
            if let reason { labels.append(.travel); reasons[.travel] = reason }
        }

        // 3. AI News — AI newsletters, lab announcements and model/product news. Brand mentions inside
        // account, security or billing notices do not count, and body text alone needs several AI terms.
        let guarded = deliveryFailure || nonNewsGuardMatcher.containsAny(in: subjectBytes)
        if !guarded && !isPromo {
            var reason: String?
            if let name = aiSenderMatcher.firstMatch(in: senderBytes) {
                reason = "From AI source “\(name)”."
            } else if aiDomainMatcher.matches(domain) || (message.listID.map { id in
                let lower = id.lowercased()
                return !lower.isEmpty && aiDomains.contains(where: { lower.contains($0) })
            } ?? false) {
                reason = "Matched AI publication or lab (\(domain))."
            } else if let hit = aiStrongMatcher.firstMatch(in: combinedUTF8(subjectBytes, senderBytes)) {
                reason = "Matched AI topic “\(hit)” in the subject."
            } else if aiWordMatcher.containsAny(in: subjectBytes),
                      aiContextMatcher.containsAny(in: subjectBytes) {
                reason = "Matched AI topic in the subject."
            } else if listLike, aiStrongMatcher.hasAtLeast(2, distinctMatchesIn: previewBytes) {
                reason = "Newsletter body covers several AI topics."
            }
            if let reason { labels.append(.aiNews); reasons[.aiNews] = reason }
        }

        // 4. Updates — orders, deliveries, security, developer and account notifications.
        if !isPromo || accountNotice {
            if let hit = updateStrongMatcher.firstMatch(in: combinedBytes) {
                labels.append(.updates); reasons[.updates] = "Matched update signal “\(hit)”."
            } else if labels.isEmpty {
                if deliveryFailure {
                    labels.append(.updates); reasons[.updates] = "Mail delivery notice."
                } else if accountNotice {
                    labels.append(.updates); reasons[.updates] = "Account or security notice."
                } else if updateServiceDomainMatcher.matches(domain), automated {
                    labels.append(.updates); reasons[.updates] = "Automated update from \(domain)."
                }
            }
        }

        return CachedSmartLabels(labels: labels, reasons: reasons)
    }
}
