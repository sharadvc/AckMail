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

    struct SummaryBlock: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case heading, bullet, paragraph }
        struct Span: Equatable, Sendable {
            let text: String
            let bold: Bool
        }
        let kind: Kind
        let spans: [Span]
    }

    /// Parses plain-text or Markdown summary output into headings, bullets, and paragraphs
    /// with bold lead-in labels, without enabling untrusted Markdown URL linkification.
    static func parseBlocks(_ note: String) -> [SummaryBlock] {
        let rawLines = note
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !rawLines.isEmpty else { return [] }

        struct RawItem {
            enum Tag { case heading, explicitBullet, plain }
            let tag: Tag
            let content: String
        }

        func stripWrappingBold(_ s: String) -> String? {
            guard s.count >= 5, s.hasPrefix("**"), s.hasSuffix("**") else { return nil }
            let inner = String(s.dropFirst(2).dropLast(2))
            guard !inner.contains("**") else { return nil }
            return inner.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func stripBulletPrefix(_ line: String) -> String? {
            if line.hasPrefix("•") || line.hasPrefix("-") || line.hasPrefix("–") || line.hasPrefix("—") {
                let rest = line.dropFirst()
                if rest.isEmpty || rest.first?.isWhitespace == true {
                    return rest.trimmingCharacters(in: .whitespaces)
                }
            }
            if line.hasPrefix("*"), !line.hasPrefix("**") {
                let rest = line.dropFirst()
                if rest.first?.isWhitespace == true {
                    return rest.trimmingCharacters(in: .whitespaces)
                }
            }
            // Numbered list item like "1. " or "2) "
            var idx = line.startIndex
            var digits = 0
            while idx < line.endIndex, line[idx].isNumber, digits < 3 {
                idx = line.index(after: idx)
                digits += 1
            }
            if digits > 0, idx < line.endIndex, (line[idx] == "." || line[idx] == ")") {
                let next = line.index(after: idx)
                if next < line.endIndex, line[next].isWhitespace {
                    return String(line[next...]).trimmingCharacters(in: .whitespaces)
                }
            }
            return nil
        }

        func cleanHeadingTitle(_ s: String) -> String {
            var title = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if let unwrapped = stripWrappingBold(title) { title = unwrapped }
            if title.hasSuffix(":") { title = String(title.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines) }
            if let unwrapped = stripWrappingBold(title) { title = unwrapped }
            return title
        }

        func isPlainHeading(_ line: String, hasMoreLines: Bool) -> Bool {
            guard hasMoreLines else { return false }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 60 else { return false }
            if trimmed.hasSuffix(":") {
                let lowered = trimmed.lowercased()
                return !lowered.hasSuffix("http:") && !lowered.hasSuffix("https:") && !trimmed.dropLast().contains(":")
            }
            let words = trimmed.split(whereSeparator: \.isWhitespace)
            guard (1...7).contains(words.count) else { return false }
            guard let last = trimmed.last, !".!?".contains(last) else { return false }
            guard !trimmed.contains(": "), !trimmed.contains(" — "), !trimmed.contains(" - ") else { return false }
            guard let first = trimmed.first, first.isUppercase || !first.isASCII else { return false }
            return true
        }

        var items: [RawItem] = []
        items.reserveCapacity(rawLines.count)

        for (i, line) in rawLines.enumerated() {
            let hasMore = i + 1 < rawLines.count
            // 1. Markdown heading (#, ##, ###)
            if line.hasPrefix("#") {
                let stripped = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !stripped.isEmpty {
                    items.append(RawItem(tag: .heading, content: cleanHeadingTitle(stripped)))
                    continue
                }
            }
            // 2. Explicit bullet
            if let bulletBody = stripBulletPrefix(line) {
                if !bulletBody.isEmpty {
                    // Promote standalone heading lines mistakenly prefixed with a bullet (e.g., "- **Key Details**")
                    if let boldOnly = stripWrappingBold(bulletBody), boldOnly.count <= 55, hasMore {
                        items.append(RawItem(tag: .heading, content: cleanHeadingTitle(boldOnly)))
                    } else if bulletBody.hasSuffix(":"), bulletBody.count <= 55, !bulletBody.dropLast().contains(":"), hasMore {
                        items.append(RawItem(tag: .heading, content: cleanHeadingTitle(bulletBody)))
                    } else {
                        items.append(RawItem(tag: .explicitBullet, content: bulletBody))
                    }
                    continue
                }
            }
            // 3. Whole-line **Bold Heading**
            if let boldOnly = stripWrappingBold(line), boldOnly.count <= 70 {
                items.append(RawItem(tag: .heading, content: cleanHeadingTitle(boldOnly)))
                continue
            }
            // 4. Plain-text section heading (e.g. "Purpose and Outcome", "Key Details")
            if isPlainHeading(line, hasMoreLines: hasMore) {
                items.append(RawItem(tag: .heading, content: cleanHeadingTitle(line)))
                continue
            }
            items.append(RawItem(tag: .plain, content: line))
        }

        // Convert runs of 2+ consecutive plain lines into bullets; keep single plain prose lines as paragraphs.
        var blocks: [SummaryBlock] = []
        blocks.reserveCapacity(items.count)
        var idx = 0
        while idx < items.count {
            let item = items[idx]
            switch item.tag {
            case .heading:
                blocks.append(SummaryBlock(kind: .heading, spans: [SummaryBlock.Span(text: item.content, bold: true)]))
                idx += 1
            case .explicitBullet:
                blocks.append(SummaryBlock(kind: .bullet, spans: parseInlineSpans(item.content)))
                idx += 1
            case .plain:
                var runEnd = idx
                while runEnd < items.count, items[runEnd].tag == .plain { runEnd += 1 }
                let runCount = runEnd - idx
                let hasHeadingNeighbor = blocks.last?.kind == .heading || (runEnd < items.count && items[runEnd].tag == .heading)
                let kind: SummaryBlock.Kind = (runCount >= 2 || !hasHeadingNeighbor && rawLines.count > 1) ? .bullet : .paragraph
                for k in idx..<runEnd {
                    blocks.append(SummaryBlock(kind: kind, spans: parseInlineSpans(items[k].content)))
                }
                idx = runEnd
            }
        }
        return blocks
    }

    static func parseInlineSpans(_ text: String) -> [SummaryBlock.Span] {
        // Parse explicit **bold** spans safely without enabling Markdown URL links.
        if text.contains("**") {
            var spans: [SummaryBlock.Span] = []
            var cursor = text.startIndex
            var bold = false
            var unmatchedStart: String.Index? = nil
            while let range = text.range(of: "**", range: cursor..<text.endIndex) {
                let chunk = String(text[cursor..<range.lowerBound])
                if !chunk.isEmpty { spans.append(SummaryBlock.Span(text: chunk, bold: bold)) }
                if !bold { unmatchedStart = range.lowerBound } else { unmatchedStart = nil }
                bold.toggle()
                cursor = range.upperBound
            }
            if bold, let start = unmatchedStart {
                // Unclosed "**": keep tail as plain text instead of bolding everything.
                let tail = String(text[start...])
                if !tail.isEmpty { spans.append(SummaryBlock.Span(text: tail, bold: false)) }
            } else if cursor < text.endIndex {
                let tail = String(text[cursor...])
                if !tail.isEmpty { spans.append(SummaryBlock.Span(text: tail, bold: false)) }
            }
            if spans.contains(where: \.bold) { return spans }
        }
        // Automatically bold concise lead-in labels like "Service consolidation: ..."
        if let colonRange = text.range(of: ": ") {
            let label = String(text[..<colonRange.lowerBound])
            let rest = String(text[colonRange.upperBound...])
            if (2...55).contains(label.count),
               !rest.trimmingCharacters(in: .whitespaces).isEmpty,
               !label.contains("."), !label.contains("!"), !label.contains("?"),
               !label.contains("://") {
                return [
                    SummaryBlock.Span(text: label + ":", bold: true),
                    SummaryBlock.Span(text: " " + rest, bold: false)
                ]
            }
        }
        return [SummaryBlock.Span(text: text, bold: false)]
    }
}
