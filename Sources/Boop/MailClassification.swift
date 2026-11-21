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

/// Conservative local organization. Categories never move mail or assert that a sender is trustworthy.
enum MailClassification {
    struct Decision {
        let category: MailCategory
        let reason: String
        let automated: Bool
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

    static func isMailingList(_ message: MailMessage) -> Bool {
        !(message.listID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(message.listUnsubscribe ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    static func isAutomated(_ message: MailMessage) -> Bool {
        let sender = message.fromAddr.lowercased().split(separator: "@").first.map(String.init) ?? ""
        let auto = (message.autoSubmitted ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let precedence = (message.precedence ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (!auto.isEmpty && auto != "no") || ["bulk", "list", "junk"].contains(precedence)
            || isMailingList(message) || ["no-reply", "noreply", "do-not-reply", "mailer-daemon", "postmaster", "notifications"].contains { sender == $0 || sender.hasPrefix($0 + "+") }
            || ["noreply", "no-reply", "donotreply", "do-not-reply", "alert", "notification", "newsletter", "mailer", "bounce", "marketing", "promo", "campaign"].contains { sender.contains($0) }
    }

    /// Content-identity key that is O(1)-sized (message id + field lengths) instead of concatenating
    /// every header/preview, which was slower than the classification it was meant to avoid.
    private static func cheapKey(_ message: MailMessage) -> String {
        "\(message.id)|\(message.subject.utf8.count)|\(message.preview.utf8.count)|\(message.fromAddr.utf8.count)|\(message.listID?.utf8.count ?? 0)|\(message.listUnsubscribe?.utf8.count ?? 0)"
    }

    private final class CachedDecision: NSObject {
        let value: Decision
        init(_ value: Decision) { self.value = value }
    }
    private static let decisions: NSCache<NSString, CachedDecision> = {
        let cache = NSCache<NSString, CachedDecision>()
        cache.countLimit = 150_000
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    static func decide(_ message: MailMessage) -> Decision {
        let key = cheapKey(message) as NSString
        if let cached = decisions.object(forKey: key) { return cached.value }
        let decision = uncachedDecision(message)
        decisions.setObject(CachedDecision(decision), forKey: key, cost: 160)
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

    static func isPromotionalOffer(_ message: MailMessage) -> Bool {
        let subject = message.subject.lowercased()
        let localPart = message.fromAddr.lowercased().split(separator: "@").first.map(String.init) ?? ""
        let accountNotice = ["verification code", "security alert", "password reset", "reset your password", "one-time code", "delivery status notification", "receipt", "invoice", "statement", "payment", "debited", "credited", "bill is", "bill due", "your bill"]
        if accountNotice.contains(where: { containsLowercasedPhrase($0, in: subject) }) { return false }
        if promoSenderTokens.contains(where: { localPart.contains($0) }) { return true }
        let preview = message.preview.lowercased()
        let combined = subject + "\n" + preview
        if promotionalPhrases.contains(where: { containsLowercasedPhrase($0, in: subject) }) {
            return true
        }
        if (isMailingList(message) || isAutomated(message)),
           promotionalPhrases.contains(where: { containsLowercasedPhrase($0, in: combined) }) {
            return true
        }
        return false
    }

    private static func uncachedDecision(_ message: MailMessage) -> Decision {
        let subject = message.subject.lowercased()
        let list = isMailingList(message)
        let automated = isAutomated(message)
        let transaction = ["verification code", "security alert", "password reset", "reset your password", "one-time code", "one time code", "order confirmation", "shipping update", "delivery status notification", "payment receipt", "your receipt", "billing problem", "account statement", "important updates"]
        if transaction.contains(where: { containsPhrase($0, in: subject) }) {
            return Decision(category: .updates, reason: "The subject identifies an account, security, order or delivery update.", automated: automated)
        }
        if isPromotionalOffer(message), automated || list {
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

    static func importanceReason(_ message: MailMessage, ownAddresses: Set<String>) -> String? {
        guard message.role == .inbox else { return nil }
        if message.providerFlagged == true { return "This message is starred or flagged in your mail account." }

        let subjectLower = message.subject.lowercased()
        let combinedLower = subjectLower + "\n" + message.preview.lowercased()
        let promo = isPromotionalOffer(message)

        // High-priority operational alerts matter even when automated (e.g. failed delivery, security alert, payment failure, flight disruption)
        if !promo, let alert = urgentAlertPhrases.first(where: { containsLowercasedPhrase($0, in: subjectLower) }) {
            return "Contains an urgent alert (“\(alert)”)."
        }

        guard !isAutomated(message), !promo else { return nil }
        let fromLower = message.fromAddr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !ownAddresses.contains(fromLower) else { return nil }

        let recipients = Set(MIME.emailAddresses(message.toAddresses ?? "").map { $0.lowercased() })
        let addressedToSelf = !recipients.isDisjoint(with: ownAddresses)

        let replying = !(message.inReplyTo ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(message.references ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || subjectLower.hasPrefix("re:")
        if replying && addressedToSelf {
            return "A direct reply addressed to your account."
        }

        let requestPhrases = [
            "please review", "please confirm", "please approve", "please share", "please send",
            "can you", "could you", "would you", "let me know", "your approval", "your feedback",
            "reply by", "deadline", "asap", "interview", "meeting", "schedule a call", "invited you"
        ]
        if requestPhrases.contains(where: { containsLowercasedPhrase($0, in: combinedLower) }) {
            return "A direct message requesting a reply, decision, or review."
        }

        if addressedToSelf {
            return "A direct personal message addressed to you."
        }
        return nil
    }

    // MARK: - Smart Labels

    private final class CachedSmartLabels: NSObject {
        let labels: [SmartLabel]
        let reasons: [SmartLabel: String]
        init(labels: [SmartLabel], reasons: [SmartLabel: String]) {
            self.labels = labels
            self.reasons = reasons
        }
    }

    private static let smartLabelCache: NSCache<NSString, CachedSmartLabels> = {
        let cache = NSCache<NSString, CachedSmartLabels>()
        cache.countLimit = 150_000
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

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
        let key = cheapKey(message) as NSString
        if let cached = smartLabelCache.object(forKey: key) { return cached }
        let computed = computeSmartLabels(for: message)
        smartLabelCache.setObject(computed, forKey: key, cost: 256)
        return computed
    }

    private static func senderParts(for message: MailMessage) -> (local: String, domain: String) {
        let rawAddr = (MIME.emailAddresses(message.fromAddr).first ?? message.fromAddr)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let pieces = rawAddr.split(separator: "@", maxSplits: 1)
        let local = pieces.first.map(String.init) ?? ""
        let domain = pieces.count > 1 ? String(pieces[1]) : ""
        return (local, domain)
    }

    private static func domainMatches(_ domain: String, patterns: [String]) -> Bool {
        guard !domain.isEmpty else { return false }
        return patterns.contains { pattern in
            // Full hostnames (e.g. "aa.com", "x.ai") must match exactly or as a real subdomain, so
            // "bbaa.com" never matches "aa.com". Partial brand tokens ("hdfcbank", "hsbc.") stay substring matches.
            if pattern.contains("."), !pattern.hasSuffix(".") {
                return domain == pattern || domain.hasSuffix("." + pattern)
            }
            return domain.contains(pattern)
        }
    }

    private static let currencyAmountRegex = try? NSRegularExpression(
        pattern: #"(?i)(?:[$€£₹]\s?\d[\d,]*(?:\.\d{1,2})?|\b(?:USD|EUR|GBP|INR|CAD|AUD|SGD)\s?\d[\d,]*(?:\.\d{1,2})?)"#
    )

    private static func containsCurrencyAmount(_ text: String) -> Bool {
        guard let regex = currencyAmountRegex else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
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

    private static let financeStrongPhrases: [String] = [
        "your receipt", "receipt from", "payment receipt", "individual receipt", "order receipt",
        "purchase receipt", "payment received", "payment confirmed", "payment successful",
        "payment failed", "payment due", "payment of", "invoice", "tax invoice", "gst invoice",
        "billing statement", "account statement", "bank statement", "credit card statement",
        "e-statement", "estatement", "statement is ready", "bill is ready", "transaction alert",
        "debited", "credited", "wire transfer", "bank transfer", "upi", "neft", "imps", "rtgs",
        "ach transfer", "direct deposit", "payout", "refund processed", "refund issued",
        "subscription renewal", "subscription receipt", "auto-pay", "autopay", "emi",
        "loan statement", "mutual fund", "demat", "contract note", "dividend", "tax return",
        "form 16", "w-2", "1099", "itr", "salary slip", "payslip", "billing problem",
        "billing update", "card ending", "a/c ending", "account ending", "amount paid",
        "charged to your", "total charged", "balance due"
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

    private static let travelStrongPhrases: [String] = [
        "boarding pass", "flight confirmation", "flight itinerary", "flight delayed",
        "flight cancelled", "flight canceled", "flight status", "flight ticket", "e-ticket",
        "eticket", "web check-in", "web checkin", "online check-in", "check-in is open",
        "check-in now", "check in for your flight", "pnr", "booking confirmation",
        "hotel reservation", "hotel booking", "stay is coming up", "upcoming trip",
        "upcoming stay", "your itinerary", "travel itinerary", "trip confirmation",
        "reservation confirmed", "train ticket", "bus ticket", "baggage allowance",
        "gate change", "airport transfer", "rental car", "car rental", "visa application",
        "passport", "lounge access", "frequent flyer", "trip with uber", "your ride",
        "your trip to", "flight to", "departure time"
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

    private static let transactionalGuardPhrases: [String] = [
        "your receipt", "receipt from", "invoice", "payment received", "payment failed",
        "billing statement", "verification code", "one-time code", "otp", "password reset",
        "reset your password", "sign in to", "login code", "confirm your email"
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

    private static func computeSmartLabels(for message: MailMessage) -> CachedSmartLabels {
        let (local, domain) = senderParts(for: message)
        let sender = message.sender.lowercased()
        let subject = message.subject.lowercased()
        let preview = message.preview.lowercased()
        let combined = subject + "\n" + preview
        let subjectSender = subject + "\n" + sender
        let listID = (message.listID ?? "").lowercased()
        let listLike = isMailingList(message)
        let isPromo = isPromotionalOffer(message)
        let deliveryFailure = containsLowercasedPhrase("delivery status notification", in: subject)
        let accountNotice = accountNoticeSubjects.contains(where: { containsLowercasedPhrase($0, in: subject) })

        var labels: [SmartLabel] = []
        var reasons: [SmartLabel: String] = [:]

        // 1. Finance — receipts, bills, statements, bank/broker/payment alerts. Never marketing or bounce notices.
        if !deliveryFailure && !isPromo {
            var reason: String?
            if let hit = financeHardPhrases.first(where: { containsLowercasedPhrase($0, in: combined) }) {
                reason = "Matched finance term “\(hit)”."
            } else if domainMatches(domain, patterns: financeDomains) || domain.hasSuffix(".bank.in")
                        || financeSenderNames.contains(where: { containsLowercasedPhrase($0, in: sender) }) {
                if let hit = financeSoftSubject.first(where: { containsLowercasedPhrase($0, in: subject) }) {
                    reason = "Financial sender with “\(hit)” in the subject."
                } else if local.contains("alert") || financeLocalParts.contains(local) {
                    reason = "Alert from a financial sender (\(domain))."
                }
            } else if !listLike, let hit = financeSoftSubject.first(where: { ["invoice", "receipt", "payment", "payments", "refund", "payout", "billing", "transaction"].contains($0) && containsLowercasedPhrase($0, in: subject) }) {
                reason = "Subject mentions “\(hit)”."
            } else if !listLike, containsCurrencyAmount(subject), financeVerbs.contains(where: { containsLowercasedPhrase($0, in: subject) }) {
                reason = "Subject contains an amount with a payment detail."
            }
            if let reason { labels.append(.finance); reasons[.finance] = reason }
        }

        // 2. Travel — real bookings, tickets, rides and itineraries. Marketing from airlines/IRCTC/Uber stays out.
        if !deliveryFailure && !isPromo && !accountNotice {
            var reason: String?
            if let hit = travelHardPhrases.first(where: { containsLowercasedPhrase($0, in: combined) }) {
                reason = "Matched travel term “\(hit)”."
            } else if domainMatches(domain, patterns: travelDomains),
                      let hit = travelSoftSubject.first(where: { containsLowercasedPhrase($0, in: subject) }) {
                reason = "Travel provider (\(domain)) with “\(hit)” in the subject."
            }
            if let reason { labels.append(.travel); reasons[.travel] = reason }
        }

        // 3. AI News — AI newsletters, lab announcements and model/product news. Brand mentions inside
        // account, security or billing notices do not count, and body text alone needs several AI terms.
        let guarded = nonNewsGuards.contains(where: { containsLowercasedPhrase($0, in: subject) }) || deliveryFailure
        if !guarded && !isPromo {
            var reason: String?
            if let name = aiSenderNames.first(where: { containsLowercasedPhrase($0, in: sender) }) {
                reason = "From AI source “\(name)”."
            } else if domainMatches(domain, patterns: aiDomains) || (!listID.isEmpty && aiDomains.contains(where: { listID.contains($0) })) {
                reason = "Matched AI publication or lab (\(domain))."
            } else if let hit = aiStrongPhrases.first(where: { containsLowercasedPhrase($0, in: subjectSender) }) {
                reason = "Matched AI topic “\(hit)” in the subject."
            } else if containsLowercasedPhrase("ai", in: subject),
                      aiContextTerms.contains(where: { containsLowercasedPhrase($0, in: subject) }) {
                reason = "Matched AI topic in the subject."
            } else if listLike {
                let hits = Set(aiStrongPhrases.filter { containsLowercasedPhrase($0, in: preview) })
                if hits.count >= 2 { reason = "Newsletter body covers several AI topics." }
            }
            if let reason { labels.append(.aiNews); reasons[.aiNews] = reason }
        }

        // 4. Updates — orders, deliveries, security, developer and account notifications.
        if !isPromo || accountNotice {
            if let hit = updateStrongPhrases.first(where: { containsLowercasedPhrase($0, in: combined) }) {
                labels.append(.updates); reasons[.updates] = "Matched update signal “\(hit)”."
            } else if labels.isEmpty {
                if deliveryFailure {
                    labels.append(.updates); reasons[.updates] = "Mail delivery notice."
                } else if accountNotice {
                    labels.append(.updates); reasons[.updates] = "Account or security notice."
                } else if domainMatches(domain, patterns: updateServiceDomains), isAutomated(message) {
                    labels.append(.updates); reasons[.updates] = "Automated update from \(domain)."
                }
            }
        }

        return CachedSmartLabels(labels: labels, reasons: reasons)
    }
}
