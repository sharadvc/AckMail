import Foundation

/// Bounds every summary request and retries an oversized segment without dropping email text.
enum SummaryBudget {
    enum Failure: Error { case contextLimit }
    static let chunkBytes = 4_000
    static let priorBytes = 12_000

    /// Tracking parameters and signed URLs are not material summary facts.
    static func cleaned(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"https?://[^\s<>\"]+"#) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result), var url = URLComponents(string: String(result[range])), let host = url.host else { continue }
            url.query = nil; url.fragment = nil
            result.replaceSubrange(range, with: url.path.count > 200 ? "[Link: \(host)]" : (url.string ?? host))
        }
        return result
    }
    static func isDraftLike(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["subject:", "dear ", "dear[", "i am writing", "betreff:", "sehr geehrte"].contains(where: value.hasPrefix)
    }

    static func chunks(_ text: String, maxBytes: Int) -> [String] {
        let limit = max(4, maxBytes)
        var result: [String] = []
        var current = String.UnicodeScalarView()
        var size = 0
        for scalar in text.unicodeScalars {
            let bytes = scalar.utf8.count
            if size + bytes > limit && !current.isEmpty {
                result.append(String(current)); current = String.UnicodeScalarView(); size = 0
            }
            current.append(scalar); size += bytes
        }
        if !current.isEmpty { result.append(String(current)) }
        return result
    }

    static func prefix(_ text: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        var result = String.UnicodeScalarView()
        var count = 0
        for scalar in text.unicodeScalars {
            let bytes = scalar.utf8.count
            if count + bytes > maxBytes { break }
            result.append(scalar); count += bytes
        }
        return String(result)
    }

    static func isContextFailure(_ text: String) -> Bool {
        let value = text.lowercased()
        return value.contains("context window") || value.contains("context length") ||
            value.contains("context_length_exceeded") || value.contains("maximum context") ||
            value.contains("context size exceeded") || value.contains("contextsizeexceeded") ||
            value.contains("context too long") || value.contains("maximum context length") ||
            value.contains("too many tokens") || value.contains("exceededcontextwindowsize")
    }

    static func summarize(_ text: String, maxChunkBytes: Int = chunkBytes, generate: (String, String) async throws -> String) async throws -> String {
        let parts = chunks(text, maxBytes: maxChunkBytes)
        guard !parts.isEmpty else { throw MailError("This email has no text to summarize.") }
        var summary = ""
        for part in parts {
            try Task.checkCancellation()
            summary = try await reduce(part, previous: summary, generate: generate)
        }
        return summary
    }

    private static func reduce(_ part: String, previous: String,
                               generate: (String, String) async throws -> String) async throws -> String {
        try Task.checkCancellation()
        do {
            let result = try await generate(part, prefix(previous, maxBytes: priorBytes))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !result.isEmpty else { throw MailError("The AI returned an empty summary. Please try again.") }
            return prefix(result, maxBytes: priorBytes)
        } catch Failure.contextLimit {
            guard part.utf8.count > 256 else {
                throw MailError("This model couldn't summarize the email, even in smaller sections. Try a different model.")
            }
            let smaller = chunks(part, maxBytes: max(128, part.utf8.count / 2))
            var summary = previous
            for segment in smaller { summary = try await reduce(segment, previous: summary, generate: generate) }
            return summary
        }
    }
}
