import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers

enum MailMagicLink {
    private static let loginCues = ["sign in", "sign-in", "log in", "log-in", "verify your email", "verify email", "magic link", "one-click login", "authenticate"]
    private static let linkCues = ["/login", "/signin", "/sign-in", "/auth", "/magic", "/verify", "/confirm", "token=", "code="]
    private static let hrefRegex = try? NSRegularExpression(pattern: #"(?is)href\s*=\s*['\"]([^'\"]+)['\"]"#)

    /// Finds a single likely authentication link. It never opens a URL automatically.
    static func detect(subject: String, text: String, html: String) -> URL? {
        let context = "\(subject)\n\(text)".lowercased()
        guard loginCues.contains(where: context.contains) else { return nil }
        guard let regex = hrefRegex else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        let candidates = regex.matches(in: html, range: range).compactMap { match -> URL? in
            guard let r = Range(match.range(at: 1), in: html) else { return nil }
            let raw = String(html[r]).replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#x3D;", with: "=")
            guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = url.host, !host.isEmpty else { return nil }
            let path = (url.path + "?" + (url.query ?? "")).lowercased()
            guard linkCues.contains(where: path.contains) else { return nil }
            return url
        }
        let distinct = Dictionary(grouping: candidates, by: { $0.absoluteString }).compactMap(\.value.first)
        return distinct.count == 1 ? distinct.first : nil
    }
}

private enum ShortDateFormatters {
    static let lock = NSLock()
    static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .none
        df.timeStyle = .short
        return df
    }()
    static let monthDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.setLocalizedDateFormatFromTemplate("MMMd")
        return df
    }()
    static let yearMonthDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.setLocalizedDateFormatFromTemplate("yMMMd")
        return df
    }()
}

func shortDate(_ d: Date?) -> String {
    guard let d else { return "" }
    let now = Date()
    let elapsed = now.timeIntervalSince(d)
    if elapsed >= -60 && elapsed < 300 { return "Just now" }
    let cal = Calendar.current
    if cal.isDateInToday(d) {
        ShortDateFormatters.lock.lock(); defer { ShortDateFormatters.lock.unlock() }
        return ShortDateFormatters.timeFormatter.string(from: d)
    }
    if cal.isDateInYesterday(d) { return "Yesterday" }
    ShortDateFormatters.lock.lock(); defer { ShortDateFormatters.lock.unlock() }
    if cal.isDate(d, equalTo: now, toGranularity: .year) {
        return ShortDateFormatters.monthDayFormatter.string(from: d)
    }
    return ShortDateFormatters.yearMonthDayFormatter.string(from: d)
}

struct HTMLView: NSViewRepresentable {
    let html: String
    let allowImages: Bool
    var onReportSpam: (() -> Void)? = nil
    var onBlockSender: (() -> Void)? = nil
    final class Coordinator: NSObject, WKNavigationDelegate {
        var sourceHTML: String?
        var allowedImages: Bool?
        var sanitizedHTML = ""
        var sanitizedSource: String?
        var displayedLinkLabels: [String: String] = [:]
        var renderGeneration = 0
        var onReportSpam: (() -> Void)?
        var onBlockSender: (() -> Void)?

        func finishSanitizing(_ sanitized: String, labels: [String: String], source: String, generation: Int) -> String? {
            guard renderGeneration == generation, sourceHTML == source else { return nil }
            displayedLinkLabels = labels
            sanitizedHTML = sanitized
            sanitizedSource = source
            return HTMLView.document(sanitizedHTML: sanitized, allowImages: allowedImages == true)
        }

        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if a.navigationType == .linkActivated, let url = a.request.url {
                decisionHandler(.cancel)
                if url.scheme?.lowercased() == "mailto" {
                    guard url.absoluteString.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
                          let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                          !comps.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          let window = w.window else { return }
                    let alert = NSAlert()
                    alert.alertStyle = .informational
                    alert.messageText = "Open email link?"
                    alert.informativeText = "Recipient: \(comps.path)"
                    alert.addButton(withTitle: "Open Mail Link")
                    alert.addButton(withTitle: "Cancel")
                    alert.buttons[0].keyEquivalent = ""
                    alert.buttons[1].keyEquivalent = "\r"
                    alert.beginSheetModal(for: window) { response in
                        if response == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
                    }
                    return
                }
                guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                      let host = url.host, let window = w.window,
                      let destination = MailLinkPrivacy.cleaned(url) else { return }
                let visibleLabel = displayedLinkLabels[url.absoluteString]
                let mismatch = MailLinkPrivacy.displayedDestinationMismatch(visibleLabel, destination: url)
                let alert = NSAlert()
                alert.messageText = mismatch ? "This link destination doesn’t match its label" : "Open this link?"
                alert.informativeText = [visibleLabel.map { "Link text: \($0)" }, "Destination: \(host)", "Tracking parameters will be removed before it opens."].compactMap { $0 }.joined(separator: "\n")
                alert.addButton(withTitle: "Open Link")
                alert.addButton(withTitle: "Report as Spam")
                alert.addButton(withTitle: "Block Sender")
                alert.addButton(withTitle: "Cancel")
                alert.alertStyle = mismatch ? .critical : .warning
                alert.beginSheetModal(for: window) { response in
                    switch response {
                    case .alertFirstButtonReturn: NSWorkspace.shared.open(destination)
                    case .alertSecondButtonReturn: self.onReportSpam?()
                    case .alertThirdButtonReturn: self.onBlockSender?()
                    default: break
                    }
                }
            } else if let url = a.request.url, url.absoluteString != "about:blank" {
                // Only allow the initial about:blank HTML document load; block meta refreshes,
                // file://, javascript:, custom schemes, and non-gesture navigations.
                decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = false
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.navigationDelegate = context.coordinator
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onReportSpam = onReportSpam
        coordinator.onBlockSender = onBlockSender
        let changed = coordinator.sourceHTML != html
        guard changed || coordinator.allowedImages != allowImages else { return }
        coordinator.allowedImages = allowImages
        coordinator.sourceHTML = html
        coordinator.renderGeneration &+= 1
        let generation = coordinator.renderGeneration
        if changed { coordinator.sanitizedSource = nil }
        if coordinator.sanitizedSource != html {
            let rawHTML = html
            DispatchQueue.global(qos: .userInitiated).async {
                let labels = MailLinkPrivacy.linkLabels(in: rawHTML)
                let sanitized = MailLinkPrivacy.removingTrackingPixels(from: rawHTML)
                DispatchQueue.main.async {
                    guard let doc = coordinator.finishSanitizing(sanitized, labels: labels, source: rawHTML, generation: generation) else { return }
                    v.loadHTMLString(doc, baseURL: nil)
                }
            }
        } else {
            let doc = Self.document(sanitizedHTML: coordinator.sanitizedHTML, allowImages: allowImages)
            v.loadHTMLString(doc, baseURL: nil)
        }
    }

    static func document(sanitizedHTML: String, allowImages: Bool) -> String {
        let sources = allowImages ? "https: http: data:" : "data:"
        return """
        <html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src \(sources); form-action 'none'; base-uri 'none';">
        <style>html{color-scheme:light dark}body{font:14px -apple-system,Helvetica,sans-serif;color:#111;background:#fff;margin:14px;overflow-wrap:anywhere}img{max-width:100%;height:auto}@media(prefers-color-scheme:dark){body{color:#e8e8ea;background:#1c1c1e}a{color:#6cb6ff}}</style></head><body>\(sanitizedHTML)</body></html>
        """
    }
}

enum MailLinkPrivacy {
    private static let trackingKeys: Set<String> = [
        "gclid", "dclid", "fbclid", "msclkid", "mc_cid", "mc_eid", "igshid",
        "yclid", "vero_id", "oly_anon_id", "oly_enc_id", "_hsenc", "_hsmi"
    ]

    static func cleaned(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = components.queryItems?.filter { item in
            let key = item.name.lowercased()
            return !key.hasPrefix("utm_") && !trackingKeys.contains(key)
        }
        if components.queryItems?.isEmpty == true { components.queryItems = nil }
        return components.url
    }

    private static let linkLabelRegex = try? NSRegularExpression(
        pattern: #"<a\b[^>]*href\s*=\s*(['\"])(.*?)\1[^>]*>(.*?)</a\s*>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let sanitizationRegexes: [NSRegularExpression] = [
        #"<img\b(?=[^>]*\bwidth\s*=\s*['\"]?\s*[01](?:px)?\b)(?=[^>]*\bheight\s*=\s*['\"]?\s*[01](?:px)?\b)[^>]*>"#,
        #"<img\b(?=[^>]*\bstyle\s*=\s*['\"][^'\"]*(?:display\s*:\s*none|visibility\s*:\s*hidden|width\s*:\s*0(?:px)?|height\s*:\s*0(?:px)?))[^>]*>"#,
        #"<script\b[^>]*>[\s\S]*?</script\s*>"#,
        #"<iframe\b[^>]*>[\s\S]*?</iframe\s*>"#,
        #"<(?:object|embed)\b[^>]*>[\s\S]*?</(?:object|embed)\s*>"#,
        #"<meta\b[^>]*http-equiv\s*=\s*['\"]?refresh['\"]?[^>]*>"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func linkLabels(in html: String) -> [String: String] {
        guard let regex = linkLabelRegex else { return [:] }
        var labels: [String: String] = [:]
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let hrefRange = Range(match.range(at: 2), in: html), let labelRange = Range(match.range(at: 3), in: html),
                  let url = URL(string: String(html[hrefRange]).replacingOccurrences(of: "&amp;", with: "&")) else { continue }
            let labelHTML = String(html[labelRange])
            let label = MIME.stripTags(labelHTML)
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty { labels[url.absoluteString] = String(label.prefix(180)) }
        }
        return labels
    }

    static func displayedDestinationMismatch(_ label: String?, destination: URL) -> Bool {
        guard let label else { return false }
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: { $0.isWhitespace }), !text.contains("@") else { return false }
        let candidate = text.contains("://") ? text : "https://" + text
        guard let visibleURL = URL(string: candidate),
              let visibleHost = visibleURL.host?.lowercased(), let destinationHost = destination.host?.lowercased() else { return false }
        guard visibleHost.contains(".") else { return false }
        return visibleHost != destinationHost && !destinationHost.hasSuffix("." + visibleHost)
    }

    static func removingTrackingPixels(from html: String) -> String {
        let stripped = sanitizationRegexes.reduce(html) { result, regex in
            regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: "")
        }
        return MailHTMLSanitizer.sanitize(stripped)
    }
}

private struct MailSnippet: Identifiable, Codable {
    var id = UUID()
    var name: String
    var body: String
}

private struct SnippetManager: View {
    @Binding var snippetsJSON: String
    @Environment(\.dismiss) private var dismiss
    @State private var snippets: [MailSnippet] = []
    @State private var selected: UUID?
    @State private var name = ""
    @State private var bodyText = ""
    @State private var loadError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Snippets").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Save reusable text on this Mac. Use {{placeholder}} for details to fill in before sending.")
                .font(.caption).foregroundStyle(.secondary)
            if loadError {
                Text("Snippets could not be read. Existing data has been preserved.").foregroundStyle(.red)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    VStack {
                        List(selection: $selected) {
                            ForEach(snippets) { snippet in Text(snippet.name).tag(snippet.id) }
                        }.onChange(of: selected) { _, id in
                            if let item = snippets.first(where: { $0.id == id }) { name = item.name; bodyText = item.body }
                        }
                        Button("New snippet", systemImage: "plus") { selected = nil; name = ""; bodyText = "" }
                    }.frame(width: 170)
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Snippet name", text: $name)
                        TextEditor(text: $bodyText).font(.body)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.stroke))
                        HStack {
                            if let selected {
                                Button("Delete", role: .destructive) {
                                    snippets.removeAll { $0.id == selected }; save(); self.selected = nil; name = ""; bodyText = ""
                                }
                            }
                            Spacer()
                            Button("Save") {
                                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                                if let selected, let index = snippets.firstIndex(where: { $0.id == selected }) {
                                    snippets[index].name = trimmed; snippets[index].body = bodyText
                                } else {
                                    let item = MailSnippet(name: trimmed, body: bodyText)
                                    snippets.append(item); selected = item.id
                                }
                                save()
                            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }
        .padding(20)
        .onAppear {
            guard let decoded = try? JSONDecoder().decode([MailSnippet].self, from: Data(snippetsJSON.utf8)) else { loadError = true; return }
            snippets = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(snippets), let encoded = String(data: data, encoding: .utf8) { snippetsJSON = encoded }
    }
}

enum AttachmentPicker {
    enum Kind { case files, images }
    static func add(to attachments: inout [OutgoingAttachment], kind: Kind = .files) throws {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if kind == .images {
            panel.allowedContentTypes = [.image]
            panel.allowsOtherFileTypes = false
            panel.message = "Choose images or GIFs (25 MB total across all attachments)."
        } else {
            panel.message = "Choose files (25 MB total across all attachments)."
        }
        guard panel.runModal() == .OK else { return }
        try AttachmentPolicy.validate(attachments)
        var pending: [OutgoingAttachment] = []
        var remaining = AttachmentPolicy.maxBytes - attachments.reduce(0) { $0 + $1.data.count }
        for url in panel.urls {
            let resource = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard resource.isRegularFile == true else { throw MailError("Choose regular files, not folders or devices.") }
            if let size = resource.fileSize, size > remaining { throw MailError(AttachmentPolicy.limitMessage) }
            let handle = try FileHandle(forReadingFrom: url)
            var data = Data()
            do {
                while data.count <= remaining {
                    let count = min(1_048_576, remaining + 1 - data.count)
                    guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { break }
                    data.append(chunk)
                }
                try handle.close()
            } catch { try? handle.close(); throw error }
            guard data.count <= remaining else { throw MailError(AttachmentPolicy.limitMessage) }
            if kind == .images && !AttachmentPolicy.isImage(data) {
                throw MailError("Choose a valid image or GIF supported by macOS. Use the paperclip for other files.")
            }
            remaining -= data.count
            pending.append(OutgoingAttachment(name: url.lastPathComponent, data: data))
        }
        attachments.append(contentsOf: pending)
    }
}

struct AttachmentChips: View {
    @Binding var attachments: [OutgoingAttachment]
    var body: some View {
        if !attachments.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(attachments) { file in
                        HStack(spacing: 5) {
                            Image(systemName: "paperclip")
                            Text(file.name).lineLimit(1)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(file.data.count), countStyle: .file)).foregroundStyle(.secondary)
                            Button { attachments.removeAll { $0.id == file.id } } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).help("Remove attachment").accessibilityLabel("Remove \(file.name)")
                        }.font(.caption).padding(8).background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }.frame(maxHeight: 44)
        }
    }
}

struct ComposeView: View {
    @ObservedObject var model: AppModel
    @FocusState private var focus: Field?
    @State private var aiInstruction = ""
    @State private var aiBusy = false
    @State private var aiResult: String?
    @State private var aiError: String?
    @AppStorage("ackmail.aiReplyTone") private var composeTone = AIWriteTone.friendly.rawValue
    @AppStorage("ackmail.aiReplyLanguage") private var composeLanguage = "English"
    @AppStorage("ackmail.snippets.v1") private var snippetsJSON = "[]"
    @State private var showSnippets = false
    @State private var showEmojiPicker = false
    @State private var emojiSelection: NSRange?
    @State private var suppressedAutocompleteField: Field?

    private func activeRecipientBinding(for field: Field) -> Binding<String>? {
        switch field {
        case .to: return $model.draft.to
        case .cc: return $model.draft.cc
        case .bcc: return $model.draft.bcc
        default: return nil
        }
    }

    private func recipientMatches(for field: Field) -> [AppModel.RecipientSuggestion] {
        guard focus == field, suppressedAutocompleteField != field else { return [] }
        let query: String
        switch field {
        case .to: query = model.draft.to
        case .cc: query = model.draft.cc
        case .bcc: query = model.draft.bcc
        default: return []
        }
        return model.recipientSuggestions(matching: query, limit: 6)
    }

    private func applyRecipientSuggestion(_ suggestion: AppModel.RecipientSuggestion, to text: inout String) {
        if let lastSep = text.lastIndex(where: { ",;".contains($0) }) {
            let prefix = text[...lastSep]
            text = "\(prefix) \(suggestion.formatted), "
        } else {
            text = "\(suggestion.formatted), "
        }
    }

    private var snippets: [MailSnippet] {
        (try? JSONDecoder().decode([MailSnippet].self, from: Data(snippetsJSON.utf8))) ?? []
    }
    private var hasUnfilledSnippetPlaceholder: Bool {
        model.draft.body.range(of: #"\{\{[^{}\n]+\}\}"#, options: .regularExpression) != nil
    }

    enum Field: Hashable { case to, cc, bcc, subject, body }

    private var fromEmail: String { model.draft.fromAddress ?? model.draft.accountID.flatMap { model.account($0)?.email } ?? "Choose an account" }
    private var canSend: Bool {
        !model.sending && !hasUnfilledSnippetPlaceholder && !model.draft.to.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            fields
            Divider().overlay(Theme.stroke)
            aiBar
            editor
            AttachmentChips(attachments: $model.draft.attachments).padding(.horizontal, 20)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focus = model.draft.to.isEmpty ? .to : .body }
        .onChange(of: model.draft.body) { _, _ in
            if model.draft.html != nil { model.draft.html = nil }
        }
        .sheet(isPresented: $showSnippets) { SnippetManager(snippetsJSON: $snippetsJSON).frame(width: 560, height: 440) }
    }

    private var header: some View {
        HStack {
            Text("New Message").font(.system(size: 15, weight: .semibold))
            Spacer()
            Button { model.detail = .empty } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Discard")
            .accessibilityLabel("Discard draft")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var fields: some View {
        VStack(spacing: 0) {
            row("From") {
                Menu {
                    ForEach(model.accounts) { a in
                        Button(a.email) { selectSender(account: a, alias: nil) }
                        ForEach(MailAliasStore.aliases(for: a.id).filter { !MIME.emailAddresses($0.address).isEmpty }) { alias in
                            Button("\(alias.address) · \(a.email)") { selectSender(account: a, alias: alias) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(fromEmail).font(.system(size: 13))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model.accounts.isEmpty)
                Spacer(minLength: 0)
            }
            Divider().overlay(Theme.stroke).padding(.leading, 20)
            recipientRow("To", field: .to, text: $model.draft.to, prompt: "Recipients")
            Divider().overlay(Theme.stroke).padding(.leading, 20)
            recipientRow("Cc", field: .cc, text: $model.draft.cc, prompt: "Add recipients")
            Divider().overlay(Theme.stroke).padding(.leading, 20)
            recipientRow("Bcc", field: .bcc, text: $model.draft.bcc, prompt: "Add recipients")
            Divider().overlay(Theme.stroke).padding(.leading, 20)
            row("Subject") {
                TextField("", text: $model.draft.subject, prompt: Text("Subject").foregroundStyle(.tertiary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .focused($focus, equals: .subject)
            }
        }
        .onChange(of: focus) { _, _ in suppressedAutocompleteField = nil }
        .onChange(of: model.draft.to) { _, _ in if suppressedAutocompleteField == .to { suppressedAutocompleteField = nil } }
        .onChange(of: model.draft.cc) { _, _ in if suppressedAutocompleteField == .cc { suppressedAutocompleteField = nil } }
        .onChange(of: model.draft.bcc) { _, _ in if suppressedAutocompleteField == .bcc { suppressedAutocompleteField = nil } }
    }

    @ViewBuilder
    private func recipientRow(_ label: String, field: Field, text: Binding<String>, prompt: String) -> some View {
        let suggestions = recipientMatches(for: field)
        VStack(alignment: .leading, spacing: 0) {
            row(label) {
                TextField("", text: text, prompt: Text(LocalizedStringKey(prompt)).foregroundStyle(.tertiary))
                    .textFieldStyle(.plain)
                    .focused($focus, equals: field)
                    .onExitCommand { suppressedAutocompleteField = field }
            }
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(suggestions) { suggestion in
                        Button {
                            applyRecipientSuggestion(suggestion, to: &text.wrappedValue)
                        } label: {
                            HStack(spacing: 8) {
                                Text(suggestion.name.isEmpty ? suggestion.email : suggestion.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                                if !suggestion.name.isEmpty && suggestion.name.caseInsensitiveCompare(suggestion.email) != .orderedSame {
                                    Text(suggestion.email)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Insert \(suggestion.formatted)")
                    }
                }
                .padding(6)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.stroke))
                .padding(.leading, 84)
                .padding(.trailing, 20)
                .padding(.bottom, 8)
            }
        }
    }

    private func selectSender(account: Account, alias: MailAlias?) {
        let oldSignature = model.draft.signature ?? MailSignature.forAccount(model.draft.accountID)
        let newSignature = alias?.signature ?? MailSignature.forAccount(account.id)
        model.draft.accountID = account.id
        model.draft.fromAddress = alias?.address.trimmingCharacters(in: .whitespacesAndNewlines)
        let replyTo = alias?.replyTo.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        model.draft.replyToAddress = replyTo.isEmpty ? nil : replyTo
        model.draft.signature = newSignature
        model.draft.body = MailSignature.replacingInitial(from: oldSignature, with: newSignature, in: model.draft.body)
    }

    private func row<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(LocalizedStringKey(label))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .frame(width: 56, alignment: .leading)
            content()
                .font(.system(size: 13))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $model.draft.body)
                .font(.system(size: 14))
                .lineSpacing(4)
                .scrollContentBackground(.hidden)
                .focused($focus, equals: .body)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            if model.draft.body.isEmpty {
                Text("Write your message…")
                    .font(.system(size: 14))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 21)
                    .padding(.vertical, 16)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func tomorrowMorning() -> Date {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    static func nextMonday() -> Date {
        Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 9, minute: 0, second: 0, weekday: 2), matchingPolicy: .nextTime) ?? Date()
    }

    private var aiBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(AIWriteTone.allCases) { tone in
                        Button {
                            composeTone = tone.rawValue
                            if !model.draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                runAI(allowEmptyInstruction: true)
                            }
                        } label: {
                            if composeTone == tone.rawValue { Label(tone.rawValue, systemImage: "checkmark") }
                            else { Text(tone.rawValue) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "paintbrush.pointed").font(.system(size: 11, weight: .medium))
                        Text(composeTone).font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(Color.primary.opacity(0.86))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(aiBusy)
                .help("Choose writing tone")

                Menu {
                    ForEach(AIOutputLanguage.all, id: \.self) { lang in
                        Button {
                            composeLanguage = lang
                            if !model.draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                runAI(allowEmptyInstruction: true)
                            }
                        } label: {
                            if composeLanguage == lang { Label(lang, systemImage: "checkmark") }
                            else { Text(lang) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "globe").font(.system(size: 11, weight: .medium))
                        Text("Output: \(AIOutputLanguage.shortLabel(for: composeLanguage))")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(Color.primary.opacity(0.82))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(aiBusy)
                .help("Choose output language")

                AIModelPickerButton(model: model, disabled: aiBusy)

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                TextField("Write with AI…", text: $aiInstruction)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .disabled(aiBusy)
                    .onSubmit { runAI() }
                Button {
                    runAI(allowEmptyInstruction: !model.draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } label: {
                    HStack(spacing: 6) {
                        if aiBusy {
                            ProgressView().controlSize(.small).tint(Theme.actionText)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(aiBusy ? "Writing…" : "Write")
                    }
                }
                    .buttonStyle(PrimaryActionStyle())
                    .disabled(aiBusy || (aiInstruction.trimmingCharacters(in: .whitespaces).isEmpty && model.draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
            .padding(8)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline))
            if let aiError {
                Text(aiError).font(.system(size: 11)).foregroundStyle(Theme.warning).lineLimit(3)
            }
            if let r = aiResult {
                Text(r).font(.system(size: 12)).textSelection(.enabled).lineLimit(8)
                HStack(spacing: 8) {
                    Button("Replace draft") {
                        let signature = MailSignature.forAccount(model.draft.accountID)
                        model.draft.body = MailSignature.preserving(from: model.draft.body, replacement: r, signature: signature)
                        aiResult = nil
                    }
                    Button("Add below") { model.draft.body += (model.draft.body.isEmpty ? "" : "\n\n") + r; aiResult = nil }
                    Button("Dismiss") { aiResult = nil }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Text("Uses your selected AI model. Nothing is sent until you press Send.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Theme.surface)
    }

    private func runAI(allowEmptyInstruction: Bool = false) {
        let instruction = aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!instruction.isEmpty || allowEmptyInstruction), !aiBusy else { return }
        guard Assistant.canRun(model.aiEngine) else {
            aiError = model.aiEngine?.isAPI == true
                ? "Add an API key for \((model.aiEngine?.title ?? "selected provider")) in Settings → AI Assistant, or pick another model."
                : "No AI engine ready. Pick a model above or configure one in Settings → AI Assistant."
            return
        }
        aiBusy = true; aiError = nil; aiResult = nil
        let tone = composeTone
        let language = composeLanguage
        Task {
            do {
                aiResult = try await model.aiWriteBody(
                    instruction: instruction,
                    current: model.draft.body,
                    tone: tone,
                    outputLanguage: language
                )
            } catch { aiError = error.localizedDescription }
            aiBusy = false
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.draft.html != nil {
                Text("Formatting is preserved until you edit the message.").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            if let e = model.draftError {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Theme.warning)
                Text(e).font(.system(size: 11)).foregroundStyle(Theme.warning).lineLimit(2)
            } else if hasUnfilledSnippetPlaceholder {
                Text("Fill in {{placeholders}} before sending.").font(.system(size: 11)).foregroundStyle(Theme.warning)
            }
            Spacer()
            Button {
                do { try AttachmentPicker.add(to: &model.draft.attachments); model.draftError = nil }
                catch { model.draftError = "Could not attach file: \(error.localizedDescription)" }
            } label: { Label("Attach", systemImage: "paperclip") }
                .buttonStyle(.borderless).help("Attach files")
            Button {
                emojiSelection = focus == .body ? (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectedRange() : nil
                showEmojiPicker.toggle()
            } label: { Image(systemName: "face.smiling") }
                .buttonStyle(.borderless).help("Insert emoji").accessibilityLabel("Insert emoji")
                .popover(isPresented: $showEmojiPicker, arrowEdge: .top) {
                    EmojiPicker { emoji in
                        let inserted = EmojiInsertion.replacingSelection(in: model.draft.body, range: emojiSelection, with: emoji)
                        model.draft.body = inserted.text
                        showEmojiPicker = false
                        focus = .body
                        DispatchQueue.main.async {
                            (NSApp.keyWindow?.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: inserted.caret, length: 0))
                        }
                    }
                }
            Menu {
                ForEach(snippets) { snippet in
                    Button(snippet.name) {
                        model.draft.body += (model.draft.body.isEmpty ? "" : "\n\n") + snippet.body
                        focus = .body
                    }
                }
                if !snippets.isEmpty { Divider() }
                Button("Manage snippets…") { showSnippets = true }
            } label: { Label("Snippets", systemImage: "text.badge.plus").font(.system(size: 12, weight: .medium)) }
                .menuStyle(.borderlessButton).fixedSize()
            Menu {
                Text("Keep AckMail open and your Mac awake and online.")
                Divider()
                Button("In 1 hour") { model.schedule(model.draft, at: Date().addingTimeInterval(3600)) }
                Button("Tomorrow at 9:00") { model.schedule(model.draft, at: Self.tomorrowMorning()) }
                Button("Monday at 9:00") { model.schedule(model.draft, at: Self.nextMonday()) }
            } label: {
                Label("Schedule", systemImage: "clock").font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(!canSend)
            Text("⌘↩")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Button { Task { await model.send() } } label: {
                HStack(spacing: 7) {
                    if model.sending {
                        ProgressView().controlSize(.small).tint(Theme.actionText)
                    } else {
                        Image(systemName: "paperplane.fill").font(.system(size: 11))
                    }
                    Text("Send").font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(PrimaryActionStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canSend)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

struct AddAccountView: View {
    @ObservedObject var model: AppModel
    var onCancel: (() -> Void)? = nil
    var onConnected: ((Account) -> Void)? = nil
    @State private var preset: Preset = .gmail
    @State private var email = ""
    @State private var username = ""
    @State private var password = ""
    @State private var acct = Account(preset: .gmail, email: "", username: "")
    @State private var showAdvanced = false
    @State private var busy = false
    @State private var error: String?
    @State private var useOAuth = false
    @State private var zohoRegion = "com"
    @State private var bridgeDetected = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add an account").font(.title3.bold())
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 8) {
                    ForEach(Preset.allCases) { p in
                        Button { select(p) } label: {
                            VStack(spacing: 2) {
                                HStack(spacing: 6) { ProviderMark(preset: p, size: 16); Text(p.title) }
                                Text(p.authLabel).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered).tint(preset == p ? .accentColor : .gray)
                    }
                }
                help
                if preset == .zoho {
                    Picker("Zoho region", selection: $zohoRegion) {
                        ForEach(Preset.zohoRegions, id: \.suffix) { Text($0.label).tag($0.suffix) }
                    }
                    .onChange(of: zohoRegion) { _, r in applyZohoRegion(r) }
                }
                TextField("Email address", text: $email).textContentType(.emailAddress)
                if !useOAuth {
                    SecureField(preset == .proton ? "Bridge-generated password" : (preset == .custom ? "Password" : "App password"), text: $password)
                }
                DisclosureGroup("Server settings", isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Username (defaults to email)", text: $username)
                        serverRow("IMAP", $acct.imapHost, $acct.imapPort, $acct.imapSecurity)
                        serverRow("SMTP", $acct.smtpHost, $acct.smtpPort, $acct.smtpSecurity)
                        TextField("Trash folder", text: $acct.trashFolder)
                        Toggle("Accept self-signed certificate", isOn: Binding(
                            get: { acct.insecureTLS },
                            set: { enabled in
                                if !enabled {
                                    acct.insecureTLS = false
                                    acct.insecureTLSConsent = nil
                                } else if TLSExceptionConsent.request(for: acct) {
                                    acct.insecureTLS = true
                                    acct.insecureTLSConsent = acct.tlsConsentScope
                                }
                            }
                        ))
                    }.padding(.top, 6)
                }
                if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
                HStack {
                    if let onCancel {
                        Button("Back", action: onCancel)
                    } else if !model.accounts.isEmpty {
                        Button("Cancel") { model.detail = .empty }
                    }
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button(busy ? "Connecting…" : (useOAuth ? "Sign in with Microsoft" : "Connect")) { connect() }.buttonStyle(.borderedProminent)
                        .disabled(busy || email.isEmpty || acct.imapHost.isEmpty || (!useOAuth && password.isEmpty))
                }
            }
            .textFieldStyle(.roundedBorder)
            .padding(16)
            .disabled(busy)
        }
        .onAppear { select(.gmail) }
    }

    @ViewBuilder var help: some View {
        switch preset {
        case .gmail:
            stepsCard
        case .outlook:
            VStack(alignment: .leading, spacing: 6) {
                Text("Sign in on Microsoft's own page and allow access. No app password needed.").font(.callout)
                Text("AckMail stores the sign-in token in your Keychain and refreshes it automatically.").font(.caption).foregroundStyle(.secondary)
            }.padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .custom:
            Text("Enter your provider's IMAP and SMTP details under Server settings.").font(.callout).foregroundStyle(.secondary)
        case .proton:
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label(bridgeDetected ? "Proton Bridge is running" : "Proton Bridge not detected",
                          systemImage: bridgeDetected ? "checkmark.circle" : "exclamationmark.circle")
                    Button("Check again") { checkBridge() }.buttonStyle(.borderless)
                }.font(.caption)
                stepsList
                Text("Bridge normally requires a paid Proton plan. If its local certificate isn't trusted, you can explicitly allow it in Server settings after verifying the host is 127.0.0.1.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Proton Bridge setup guide") {
                    if let url = URL(string: "https://proton.me/support/protonmail-bridge-install") { NSWorkspace.shared.open(url) }
                }
            }.padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        default:
            stepsCard
        }
    }

    @ViewBuilder var stepsList: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(preset.steps.enumerated()), id: \.offset) { i, t in
                Text("\(i + 1). \(t)").font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    @ViewBuilder var appPasswordButton: some View {
        if let u = preset.appPasswordURL {
            Button("Open \(preset.title) app password page") { if let url = URL(string: u) { NSWorkspace.shared.open(url) } }
        }
    }
    var stepsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            stepsList
            appPasswordButton
            Text("App passwords only work for mail, live in your Mac's Keychain, and can be revoked any time without changing your main password.").font(.caption).foregroundStyle(.secondary)
        }.padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    func serverRow(_ label: String, _ host: Binding<String>, _ port: Binding<Int>, _ sec: Binding<Security>) -> some View {
        HStack {
            Text(label).frame(width: 40, alignment: .leading)
            TextField("host", text: host)
            TextField("port", value: port, format: .number.grouping(.never)).frame(width: 70)
            Picker("", selection: sec) { ForEach(Security.allCases) { Text($0.label).tag($0) } }.labelsHidden().frame(width: 110)
        }
    }

    func applyZohoRegion(_ suffix: String) {
        acct.imapHost = "imap.zoho.\(suffix)"
        acct.smtpHost = "smtp.zoho.\(suffix)"
    }

    func select(_ p: Preset) {
        preset = p
        let keep = (acct.email, acct.username)
        acct = Account(preset: p, email: keep.0, username: keep.1)
        error = nil
        showAdvanced = p == .custom || p == .proton
        useOAuth = p.oauthProvider != nil
        if p == .zoho { zohoRegion = "com"; applyZohoRegion("com") }
        if p == .proton { checkBridge() }
    }

    private func checkBridge() {
        bridgeDetected = NSWorkspace.shared.runningApplications.contains {
            let name = ($0.localizedName ?? "").lowercased()
            let bundle = ($0.bundleIdentifier ?? "").lowercased()
            return (name.contains("proton") && name.contains("bridge")) ||
                   (bundle.contains("proton") && bundle.contains("bridge"))
        }
    }

    func connect() {
        if let error = model.accountStoreError { self.error = error; return }
        var a = acct
        a.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        a.username = trimmedUsername.isEmpty ? a.email : trimmedUsername
        a.imapHost = a.imapHost.trimmingCharacters(in: .whitespacesAndNewlines)
        a.smtpHost = a.smtpHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPassword = preset.normalizedPassword(password)
        guard !a.email.isEmpty, !a.email.contains(where: { $0.isWhitespace }),
              a.email.contains("@") else { error = "Enter a valid email address."; return }
        guard !model.accounts.contains(where: { $0.email.caseInsensitiveCompare(a.email) == .orderedSame }) else {
            error = "This email account is already connected."; return
        }
        guard !a.username.contains(where: { $0.isNewline }) else { error = "Username cannot contain line breaks."; return }
        guard !a.imapHost.isEmpty, !a.smtpHost.isEmpty else { error = "Enter both IMAP and SMTP server names."; return }
        guard (1...65535).contains(a.imapPort), (1...65535).contains(a.smtpPort) else {
            error = "IMAP and SMTP ports must be between 1 and 65535."; return
        }
        guard (a.imapSecurity != .none || MailTransportSecurity.permitsPlaintext(host: a.imapHost)),
              (a.smtpSecurity != .none || MailTransportSecurity.permitsPlaintext(host: a.smtpHost)) else {
            error = "Unencrypted mail connections are allowed only for a local loopback server. Select SSL/TLS or STARTTLS."; return
        }
        guard useOAuth || (!normalizedPassword.isEmpty && !normalizedPassword.contains(where: { $0.isNewline })) else {
            error = "Enter a password without line breaks."; return
        }
        if preset == .proton, a.insecureTLS,
           !(["127.0.0.1", "localhost"].contains(a.imapHost.lowercased()) && ["127.0.0.1", "localhost"].contains(a.smtpHost.lowercased())) {
            error = "Allowing Bridge's self-signed certificate is limited to local addresses."
            return
        }
        busy = true; error = nil
        Task {
            do {
                if useOAuth, let o = preset.oauthProvider {
                    a.oauth = o
                    let clientID = o.clientID
                    a.oauthClientID = clientID
                    let t = try await OAuth.signIn(o, email: a.email, clientID: clientID)
                    try Keychain.set(String(decoding: try JSONEncoder().encode(t), as: UTF8.self), for: OAuth.keychainKey(a))
                }
                try await model.addAccount(a, password: normalizedPassword)
                onConnected?(a)
            }
            catch {
                if a.oauth != nil, model.accountStoreError == nil, !model.accounts.contains(where: { $0.id == a.id }) {
                    Keychain.delete(OAuth.keychainKey(a))
                }
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
