import Foundation

/// Display text only: no web view, external resources or AI processing.
struct MailPreviewContent {
    static let displayLimit = 200_000
    let text: String
    let truncated: Bool
    let attachmentCount: Int

    init(_ parsed: MIME.Parsed) {
        let original: String
        if let plain = parsed.text, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            original = plain
        } else {
            let html = (parsed.html ?? "")
                .replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "<(?:br\\s*/?|/p|/div|/li|/tr|/h[1-6])\\s*>", with: "\n", options: [.regularExpression, .caseInsensitive])
            original = MIME.stripTags(html)
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
        }
        let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        truncated = trimmed.count > Self.displayLimit
        text = String(trimmed.prefix(Self.displayLimit))
        attachmentCount = parsed.attachments.count
    }
}
