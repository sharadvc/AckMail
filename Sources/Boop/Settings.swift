import SwiftUI
import AppKit

/// Full settings: general, mail accounts, the notch, the AI assistant setup, and about.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var section: Pane = .general
    @State private var contactsAccessStatus: String?
    @State private var backupStatus: String?
    @AppStorage("appearanceTheme") private var appearanceTheme = "system"
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @AppStorage("useContactPhotos") private var useContactPhotos = true
    @AppStorage("useGravatarPhotos") private var useGravatarPhotos = true
    @AppStorage("useBrandLogos") private var useBrandLogos = true
    @AppStorage("notificationAccount") private var notificationAccount = ""
    @AppStorage("notificationSender") private var notificationSender = ""
    @AppStorage("notificationImportantOnly") private var notificationImportantOnly = false
    @AppStorage("ackmail.signature") private var mailSignature = ""
    @AppStorage("ackmail.signatures.v1") private var accountSignaturesJSON = "{}"
    @AppStorage("ackmail.threadStyles.v1") private var threadStylesJSON = "{}"
    @State private var signatureAccountID = "default"
    @State private var mailRules = MailRuleStore.all()
    @State private var blockedSenders = MailSenderBlocklist.all().sorted()
    @AppStorage("notchQuickReply") private var notchQuickReply = true
    @AppStorage("autoArchiveVerificationCodes") private var autoArchiveVerificationCodes = true
    @AppStorage("ackmail.translationTerms") private var translationTerms = ""
    @AppStorage("ackmail.undoSendSeconds") private var undoSendSeconds = 10
    @AppStorage("ackmail.requestReadReceipts") private var requestReadReceipts = false

    enum Pane: String, CaseIterable, Identifiable {
        case general, accounts, notch, connections, assistant, mcp, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .accounts: return "Accounts"
            case .notch: return "Notch"
            case .connections: return "Connections"
            case .assistant: return "AI Assistant"
            case .mcp: return "MCP Access"
            case .about: return "About"
            }
        }
        var tint: Color {
            switch self {
            case .general: return Color(red: 0.45, green: 0.45, blue: 0.50)
            case .accounts: return Color(red: 0.20, green: 0.52, blue: 0.95)
            case .notch: return Color(red: 0.12, green: 0.12, blue: 0.14)
            case .connections: return Color(red: 0.20, green: 0.60, blue: 0.56)
            case .assistant: return Theme.accent
            case .mcp: return Color(red: 0.20, green: 0.60, blue: 0.56)
            case .about: return Color(red: 0.55, green: 0.55, blue: 0.58)
            }
        }
        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .accounts: return "person.2"
            case .notch: return "rectangle.topthird.inset.filled"
            case .connections: return "network"
            case .assistant: return "sparkles"
            case .mcp: return "point.3.connected.trianglepath.dotted"
            case .about: return "info.circle"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Settings")
                    .font(.system(size: 22, weight: .semibold))
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
                    .padding(.bottom, 12)
                ForEach(Pane.allCases) { p in navRow(p) }
                Spacer()
            }
            .frame(width: 200)
            .frame(maxHeight: .infinity)
            .background(Theme.canvas)
            Divider()
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Group {
                    switch section {
                    case .general: generalPane
                    case .accounts: accountsPane
                    case .notch: notchPane
                    case .connections: ConnectionAuditView()
                    case .assistant: AssistantSettings(model: model)
                    case .mcp: MCPSettingsView(model: model)
                    case .about: aboutPane
                    }
                }
                .frame(maxWidth: 680, maxHeight: .infinity)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.canvas)
        .onAppear { normalizeLanguage() }
        .onChange(of: appLanguage) { _, _ in
            normalizeLanguage()
            NotificationCenter.default.post(name: AppLanguage.didChange, object: nil)
        }
    }

    private func createBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AckMail Backup.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            model.flushComposerDraft()
            let data = try BackupRestore.export()
            try BackupRestore.writeExport(data, to: url)
            backupStatus = "Backup saved. Store it somewhere private."
        } catch { backupStatus = "Could not create backup: \(error.localizedDescription)" }
    }

    private func restoreBackup() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 100_000_000 else { throw MailError("Backup is too large.") }
            let data = try Data(contentsOf: url)
            let alert = NSAlert()
            alert.messageText = "Restore this backup?"
            alert.informativeText = "This replaces accounts, settings, assistant history, snoozes, reminders and scheduled messages when AckMail next starts. Restored scheduled messages are paused for review. Passwords and tokens are not included; accounts may need to sign in again."
            alert.addButton(withTitle: "Restore on next launch")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try BackupRestore.stage(data)
            backupStatus = "Backup validated. Quit and reopen AckMail to finish restoring."
        } catch { backupStatus = "Could not restore backup: \(error.localizedDescription)" }
    }

    private func normalizeLanguage() {
        guard appLanguage != "system", !AppLanguage.supported.contains(appLanguage) else { return }
        appLanguage = "en"
    }

    private func navRow(_ p: Pane) -> some View {
        let selected = section == p
        return Button { section = p } label: {
            HStack(spacing: 12) {
                Image(systemName: p.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.tint))
                Text(LocalizedStringKey(p.title))
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle(selected: selected))
        .padding(.horizontal, 8)
    }

    private var generalPane: some View {
        Form {
            Section("Backup and restore") {
                Text("Back up accounts, settings, assistant history, snoozes, reminders, and scheduled messages. Passwords, tokens, and cached email bodies are not included. Backup files contain private information.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Create backup…") { createBackup() }
                    Button("Restore backup…") { restoreBackup() }
                }
                if let backupStatus { Text(backupStatus).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Language") {
                Picker("App language", selection: $appLanguage) {
                    Text("Follow System").tag("system")
                    Text("English").tag("en")
                    Text("Español").tag("es")
                    Text("Deutsch").tag("de")
                    Text("हिन्दी").tag("hi")
                }
                Text("Changes the app interface. Email and AI responses keep their original language.")
                    .font(.caption).foregroundStyle(.secondary)
                if appLanguage != "en" && appLanguage != "system" {
                    Text("Interface translations apply throughout AckMail. Provider names, email content and external system messages may retain their original language.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if #available(macOS 15.0, *) {
                    Text("To translate an email, open it and choose Translate. Translation runs on this Mac; available languages and downloads are managed by macOS.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Email translation requires macOS 15 or later.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if #available(macOS 15.0, *) {
                Section("Translation accuracy") {
                    Text("Email translation uses Apple’s highest-quality on-device model when it is available. Terms below are kept exactly as written. Add one term per line, or use source = preferred wording.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $translationTerms)
                        .font(.body)
                        .frame(minHeight: 82)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.stroke))
                    Text("Examples: GLP-1   ·   ConsumerLab = ConsumerLab   ·   AckMail")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Appearance") {
                Picker("Theme", selection: $appearanceTheme) {
                    ForEach(AppearanceTheme.allCases) { theme in
                        Text(LocalizedStringKey(theme.title)).tag(theme.rawValue)
                    }
                }
                let palette = (AppearanceTheme(rawValue: appearanceTheme) ?? .system).palette
                HStack(spacing: 7) {
                    ForEach([palette.0, palette.1, palette.2, palette.3], id: \.self) { hex in
                        Circle().fill(Theme.color(hex)).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                    }
                    Text("Applies to the window and menu-bar popover.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Email signature") {
                Picker("Signature for", selection: $signatureAccountID) {
                    Text("All accounts (default)").tag("default")
                    ForEach(model.accounts) { account in Text(account.email).tag(account.id.uuidString) }
                }
                Text(signatureAccountID == "default"
                     ? "Saved automatically and added to new messages and replies. You can edit it before sending."
                     : "This signature overrides the default for this account. Leave it blank to send without a signature.")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: signatureBinding).font(.body).frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.stroke))
            }
            Section("Read receipts") {
                Toggle("Request a read receipt when supported", isOn: $requestReadReceipts)
                Text("Adds a standard receipt request to outgoing mail. The recipient’s mail app may ignore or decline it; AckMail cannot guarantee a receipt.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Conversation view") {
                if model.accounts.isEmpty {
                    Text("Add an account to choose its conversation style.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(model.accounts) { account in
                        Picker(account.email, selection: threadStyleBinding(for: account.id)) {
                            Text("Conversation · oldest first").tag("conversation")
                            Text("Classic · newest first").tag("classic")
                        }
                    }
                    Text("This controls the message order in each conversation for that account.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Sender photos") {
                Toggle("Show photos from Contacts", isOn: Binding(
                    get: { useContactPhotos },
                    set: { enabled in
                        guard enabled else { useContactPhotos = false; return }
                        if ContactPhotoStore.isAuthorized { useContactPhotos = true }
                        else {
                            ContactPhotoStore.requestAccess { granted, error in
                                useContactPhotos = granted
                                NotificationCenter.default.post(name: .ackmailContactsAccessChanged, object: nil)
                                contactsAccessStatus = granted ? "Contact photos enabled." : (error ?? "Contacts access was not granted. You can change it in System Settings → Privacy & Security → Contacts.")
                            }
                        }
                    }
                ))
                Toggle("Show company & sender logos", isOn: $useBrandLogos)
                Toggle("Allow Gravatar sender photos", isOn: $useGravatarPhotos)
                Text("AckMail resolves company logos from sender domains and falls back to Contacts or Gravatar for personal addresses.")
                    .font(.caption).foregroundStyle(.secondary)
                if let contactsAccessStatus { Text(contactsAccessStatus).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Startup") {
                Toggle("Open AckMail at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
            }
            Section("Mail") {
                Picker("Undo Send delay", selection: $undoSendSeconds) {
                    Text("Off").tag(0)
                    ForEach([5, 10, 15, 20, 30], id: \.self) { seconds in Text("\(seconds) seconds").tag(seconds) }
                }
                Text("Undo or ⌘Z restores the message before it leaves the queue.").font(.caption).foregroundStyle(.secondary)
                Picker("Check for new mail", selection: $model.refreshSeconds) {
                    Text("Every 15 seconds").tag(15.0)
                    Text("Every 30 seconds").tag(30.0)
                    Text("Every minute").tag(60.0)
                    Text("Every 5 minutes").tag(300.0)
                    Text("Every 15 minutes").tag(900.0)
                }
                Picker("Waiting for Reply after", selection: $model.followUpDays) {
                    ForEach([2, 3, 5, 7], id: \.self) { days in
                        Text("\(days) days").tag(days)
                    }
                }
                Text("Only recent, direct messages to someone outside your accounts appear here when no reply has arrived. Newsletters, automated mail, forwards, and threads older than three weeks are left out.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Rules that run as mail arrives") {
                Text("Rules run on new inbox messages on this Mac. Body matching downloads the full message only when a rule needs it.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach($mailRules) { $rule in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Toggle("Enabled", isOn: $rule.enabled).labelsHidden()
                            TextField("Sender contains", text: $rule.senderContains)
                                .textFieldStyle(.roundedBorder)
                            Button(role: .destructive) {
                                mailRules.removeAll { $0.id == rule.id }
                            } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).help("Delete rule")
                        }
                        Picker("Account", selection: $rule.accountID) {
                            Text("All accounts").tag("")
                            ForEach(model.accounts) { account in Text(account.email).tag(account.id.uuidString) }
                        }
                        TextField("Subject contains", text: $rule.subjectContains)
                            .textFieldStyle(.roundedBorder)
                        TextField("Message text contains (optional)", text: $rule.bodyContains)
                            .textFieldStyle(.roundedBorder)
                        TextField("Mailing list contains (optional)", text: Binding(get: { rule.mailingListContains ?? "" }, set: { rule.mailingListContains = $0 }))
                            .textFieldStyle(.roundedBorder)
                        Picker("Then", selection: $rule.action) {
                            ForEach(MailRuleAction.allCases) { action in Text(action.title).tag(action) }
                        }
                        Text("Leave all match fields blank until you configure a condition. Empty rules do nothing.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }
                Button("Add rule", systemImage: "plus") { mailRules.append(MailRule()) }
            }
            Section("Blocked senders") {
                if blockedSenders.isEmpty {
                    Text("No senders are blocked.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(blockedSenders, id: \.self) { sender in
                        HStack {
                            Text(sender).lineLimit(1)
                            Spacer()
                            Button("Unblock") {
                                MailSenderBlocklist.remove(sender)
                                blockedSenders = MailSenderBlocklist.all().sorted()
                            }.buttonStyle(.borderless)
                        }
                    }
                }
                Text("New messages from blocked senders are moved to Junk when AckMail syncs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Shortcuts") {
                LabeledContent("Command palette", value: "⌘K")
                LabeledContent("Compose", value: "⌘N")
                LabeledContent("Show or hide notch", value: "⌥⌘N")
                LabeledContent("Send", value: "⌘↩")
                LabeledContent("Reply", value: "⌘R")
                LabeledContent("Forward", value: "⇧⌘F")
                LabeledContent("Archive", value: "⌃⌘A")
                LabeledContent("Move to Trash", value: "⌘⌫")
                LabeledContent("Toggle read", value: "⇧⌘U")
                LabeledContent("Settings", value: "⌘,")
                ForEach(Array(model.accounts.prefix(9).enumerated()), id: \.element.id) { index, account in
                    LabeledContent(account.email, value: "⌘\(index + 1)")
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: mailRules) { _, rules in MailRuleStore.save(rules) }
    }

    private var signatureBinding: Binding<String> {
        Binding(
            get: {
                guard signatureAccountID != "default" else { return mailSignature }
                return accountSignatures()[signatureAccountID] ?? mailSignature
            },
            set: { value in
                guard signatureAccountID != "default" else { mailSignature = value; return }
                var values = accountSignatures()
                values[signatureAccountID] = value
                guard let data = try? JSONEncoder().encode(values), let json = String(data: data, encoding: .utf8) else { return }
                accountSignaturesJSON = json
            }
        )
    }

    private func accountSignatures() -> [String: String] {
        guard let data = accountSignaturesJSON.data(using: .utf8),
              let values = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return values
    }

    private func threadStyleBinding(for accountID: UUID) -> Binding<String> {
        Binding(
            get: { threadStyles()[accountID.uuidString] ?? "conversation" },
            set: { value in
                var styles = threadStyles()
                if value == "conversation" { styles.removeValue(forKey: accountID.uuidString) }
                else { styles[accountID.uuidString] = value }
                guard let data = try? JSONEncoder().encode(styles), let json = String(data: data, encoding: .utf8) else { return }
                threadStylesJSON = json
            }
        )
    }

    private func threadStyles() -> [String: String] {
        guard let data = threadStylesJSON.data(using: .utf8),
              let values = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return values
    }

    private var accountsPane: some View {
        Form {
            Section("Connected accounts") {
                if model.accounts.isEmpty {
                    Text("No accounts yet.").foregroundStyle(.secondary)
                }
                ForEach(model.accounts) { a in
                    HStack(spacing: 12) {
                        ProviderMark(preset: a.preset, size: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.email)
                            Text(a.oauth != nil ? "\(a.preset.title) · OAuth" : a.preset.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(a.addedAt.map { "Added \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Added date unavailable")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(model.lastAccountSync[a.id].map { "Inbox synced \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Inbox not synced yet")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("\(model.loadedCount(for: a.id).formatted()) cached · \(model.folders[a.id]?.count ?? 0) folders · \(model.liveStatus[a.id] ?? "Connecting")")
                                .font(.caption).foregroundStyle(.secondary)
                            if let e = model.errors[a.id] {
                                Text(e).font(.caption).foregroundStyle(Theme.warning).lineLimit(2)
                            }
                        }
                        Spacer()
                        Button("Sync now") { Task { await model.retrySync(for: a) } }
                            .disabled(model.loading)
                        Button("Remove", role: .destructive) { model.removeAccount(a) }
                    }
                }
            }
            Section("Sender aliases") {
                Text("Add addresses your provider has authorized for sending. Replies can use the address the original message was sent to.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(model.accounts) { account in MailAliasEditor(account: account) }
            }
            Section {
                Button("Add account…") { model.detail = .addAccount }
            }
        }
        .formStyle(.grouped)
    }

    private var notchPane: some View {
        Form {
            Section("Notch") {
                Toggle("Show the notch drop-down", isOn: $model.notchEnabled)
                Toggle("Reply from new-mail notifications", isOn: $notchQuickReply)
                    .disabled(!model.notchEnabled)
                Toggle("Archive verification-code emails after copying", isOn: $autoArchiveVerificationCodes)
                    .disabled(!model.notchEnabled)
                Text("New mail appears briefly in a compact notch notification. Verification codes are shown when detected in the subject or preview.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Notify for", selection: $notificationAccount) {
                    Text("All accounts").tag("")
                    ForEach(model.accounts) { account in
                        Text(account.email).tag(account.id.uuidString)
                    }
                }
                TextField("Sender contains (optional)", text: $notificationSender)
                Toggle("Only important mail", isOn: $notificationImportantOnly)
                Text("Important mail is classified using sender and mailing-list heuristics.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Show test notification") { model.onTestNotch?() }
                    .disabled(!model.notchEnabled)
                Text("The test displays a sample verification code; it does not create or send mail.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var aboutPane: some View {
        Form {
            Section("AckMail") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
                LabeledContent("Mail", value: "IMAP and SMTP, stored only on this Mac")
            }
        }
        .formStyle(.grouped)
    }
}

private struct MailAliasEditor: View {
    let account: Account
    @State private var aliases: [MailAlias]

    init(account: Account) {
        self.account = account
        _aliases = State(initialValue: MailAliasStore.aliases(for: account.id))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(account.email).font(.system(size: 12, weight: .semibold))
            ForEach($aliases) { $alias in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField("Alias address", text: $alias.address).textFieldStyle(.roundedBorder)
                        Button(role: .destructive) { aliases.removeAll { $0.id == alias.id } } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless).help("Remove alias")
                    }
                    TextField("Reply-To address (optional)", text: $alias.replyTo).textFieldStyle(.roundedBorder)
                    Toggle("Use this alias’s own signature", isOn: Binding(
                        get: { alias.signature != nil },
                        set: { enabled in if !enabled { alias.signature = nil } else if alias.signature == nil { alias.signature = "" } }
                    ))
                    if alias.signature != nil {
                        TextEditor(text: Binding(get: { alias.signature ?? "" }, set: { alias.signature = $0 }))
                            .font(.system(size: 12)).frame(minHeight: 48, maxHeight: 90)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.stroke))
                    }
                }
                .padding(9)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            Button("Add sender address", systemImage: "plus") { aliases.append(MailAlias()) }
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 5)
        .onChange(of: aliases) { _, value in MailAliasStore.save(value, for: account.id) }
    }
}

/// AI assistant setup: which installed tool to use, a connection test, instructions and privacy.
struct AssistantSettings: View {
    @ObservedObject var model: AppModel
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        Form {
            Section("Installed tools") {
                ForEach(Assistant.installed) { e in
                    LabeledContent(e.title) {
                        if let p = Assistant.path(for: e) {
                            Text(p).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        } else {
                            Text("Not installed").foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Local tools run on this Mac with your existing sign-in. API providers can be configured below with your own key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("API keys") {
                ForEach(Assistant.Engine.allCases.filter(\.isAPI)) { e in
                    AssistantAPIKeyRow(engine: e)
                }
                Text("Keys are saved in macOS Keychain and sent only to the provider you select. API usage may be billed by that provider.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Engine") {
                Picker("Use", selection: $model.aiEngine) {
                    Text("Automatic (first configured)").tag(Assistant.Engine?.none)
                    ForEach(Assistant.selectable) { e in Text(e.title).tag(Optional(e)) }
                }
            }
            Section("Models") {
                ForEach(Assistant.Engine.allCases) { e in
                    LabeledContent(e.title) {
                        TextField("Default", text: Binding(
                            get: { model.aiModels[e.rawValue] ?? "" },
                            set: { model.aiModels[e.rawValue] = $0 }))
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 220)
                    }
                }
                Text("Leave blank to use the provider default. API providers use the model shown as their default in the picker.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Connection test") {
                HStack {
                    Button("Run test") { runTest() }
                        .disabled(testing || !Assistant.canRun(model.aiEngine))
                    if testing { ProgressView().controlSize(.small) }
                    if let testResult {
                        Text(testResult)
                            .font(.caption)
                            .foregroundStyle(testResult.hasPrefix("Works") ? Color.secondary : Theme.warning)
                            .lineLimit(3)
                    }
                }
            }
            Section("Instructions") {
                TextEditor(text: $model.assistantInstructions)
                    .font(.system(size: 13))
                    .frame(minHeight: 90)
                Text("Added to every request. For example: sign off as Sharad, keep replies under 120 words, never accept meetings without asking.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Privacy") {
                Toggle("Let AckAI read full message bodies", isOn: $model.assistantReadsBodies)
                Text(model.assistantReadsBodies
                     ? "Full message text and attachment text can be sent to the selected AI engine (API keys, OTPs, and temporary passwords are automatically redacted before cloud calls). Turn this off to limit AckAI to sender, subject, date, and preview."
                     : "Off by default until you opt in. AckAI sees sender, subject, date, and preview only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("Clear AckAI history", role: .destructive) {
                        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                            .appendingPathComponent("Boop/assistant-history.json")
                        ChatHistoryFileStore.clear(at: url)
                        PromptAuditLog.shared.clear()
                    }
                    Button("Reset writing style") {
                        VoiceAndMemoryStore.shared.resetStyle()
                    }
                }
            }
            Section("Autonomy & Background Agent") {
                Picker("Autonomy mode", selection: Binding(
                    get: { AutonomyPolicy.currentMode },
                    set: { AutonomyPolicy.currentMode = $0 }
                )) {
                    ForEach(AutonomyMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Toggle("Background triage (needs reply / FYI)", isOn: Binding(
                    get: { ProactiveInboxEngine.triageEnabled },
                    set: { UserDefaults.standard.set($0, forKey: "ackmail.bg.triage") }
                ))
                Toggle("Pre-draft reply suggestions (never auto-sent)", isOn: Binding(
                    get: { ProactiveInboxEngine.preDraftEnabled },
                    set: { UserDefaults.standard.set($0, forKey: "ackmail.bg.predraft") }
                ))
                Toggle("Extract commitments from sent mail", isOn: Binding(
                    get: { ProactiveInboxEngine.commitmentsEnabled },
                    set: { UserDefaults.standard.set($0, forKey: "ackmail.bg.commitments") }
                ))
                Toggle("Daily mail brief on Home", isOn: Binding(
                    get: { ProactiveInboxEngine.dailyBriefEnabled },
                    set: { UserDefaults.standard.set($0, forKey: "ackmail.bg.dailyBrief") }
                ))
                Text("Sending, forwarding, Trash/Junk, bulk moves, unsubscribes, RSVPs, and scheduling ALWAYS require native confirmation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Usage, Cost Cap & Audit") {
                let today = AIUsageTracker.shared.todayBucket()
                let budget = AIUsageTracker.shared.checkBudget()
                LabeledContent("Today's calls") { Text("\(today.totalCalls) (\(today.totalBackgroundCalls) background)") }
                LabeledContent("Today's tokens") { Text("\(today.totalTokensIn.formatted()) in · \(today.totalTokensOut.formatted()) out") }
                LabeledContent("Estimated spend today") {
                    Text(String(format: "$%.4f / $%.2f", today.totalCostUSD, AIUsageTracker.shared.dailyCapUSD()))
                        .foregroundStyle({
                            if case .exceeded = budget { return Color.red }
                            if case .warning80 = budget { return Theme.warning }
                            return Color.primary
                        }())
                }
                Picker("Daily AI cost cap", selection: Binding(
                    get: { AIUsageTracker.shared.dailyCapUSD() },
                    set: { UserDefaults.standard.set($0, forKey: "ackmail.aiDailyCostCapUSD") }
                )) {
                    Text("$1.00 / day").tag(1.0)
                    Text("$5.00 / day").tag(5.0)
                    Text("$10.00 / day").tag(10.0)
                    Text("$25.00 / day").tag(25.0)
                }
                let auditEntries = PromptAuditLog.shared.recent()
                DisclosureGroup("What was sent to the model (\(auditEntries.count) recent)") {
                    if auditEntries.isEmpty {
                        Text("No AckAI turns recorded in this session yet.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(auditEntries.prefix(5)) { entry in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(entry.timestamp.formatted(date: .omitted, time: .shortened)) · \(entry.engine) (\(entry.model)) · redacted: \(entry.redactedSecretsCount)")
                                    .font(.caption.weight(.semibold))
                                Text(String(entry.userPayload.prefix(240)))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func runTest() {
        testing = true
        testResult = nil
        Task {
            do {
                let reply = try await Assistant.run("Reply with the single word: ok", engine: model.aiEngine)
                testResult = "Works: \(reply.prefix(60))"
            } catch {
                testResult = error.localizedDescription
            }
            testing = false
        }
    }
}

private struct AssistantAPIKeyRow: View {
    let engine: Assistant.Engine
    @State private var key = ""
    @State private var hasSavedKey = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(engine.title).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(hasSavedKey ? "Saved in Keychain" : "Not configured")
                    .font(.caption).foregroundStyle(hasSavedKey ? Color.green : Theme.secondary)
            }
            HStack(spacing: 8) {
                SecureField(hasSavedKey ? "Enter a new key to replace" : "Paste API key", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.password)
                    .onSubmit(save)
                Button("Save") { save() }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if hasSavedKey {
                    Button("Remove", role: .destructive) {
                        if let id = engine.apiKeyID { Keychain.delete(id) }
                        key = ""; hasSavedKey = false; message = "Removed from Keychain"
                    }
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(message.hasPrefix("Saved") || message.hasPrefix("Removed") ? Theme.secondary : Theme.warning) }
        }
        .onAppear { hasSavedKey = engine.apiKeyID.map { Keychain.get($0) != nil } ?? false }
    }

    private func save() {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let id = engine.apiKeyID else { return }
        do {
            try Keychain.set(value, for: id)
            key = ""; hasSavedKey = true; message = "Saved securely in macOS Keychain"
        } catch { message = error.localizedDescription }
    }
}

/// Configures AckMail's local stdio MCP server and keeps its account scope explicit.
struct MCPSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var allowedAccountIDs = Set(UserDefaults.standard.stringArray(forKey: "mcpAllowedAccountIDs") ?? [])
    @State private var client = "Codex"
    @State private var copied = false
    @State private var enabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
    @State private var writeEnabled = UserDefaults.standard.bool(forKey: "mcpWriteEnabled")

    private var command: String { Bundle.main.executableURL?.path ?? "/Applications/AckMail.app/Contents/MacOS/AckMail" }

    var body: some View {
        Form {
            Section("Local MCP server") {
                Toggle("Enable AckMail for AI clients", isOn: Binding(
                    get: { enabled },
                    set: { value in enabled = value; UserDefaults.standard.set(value, forKey: "mcpEnabled") }
                ))
                Text("AckMail runs as a local stdio process for Claude, Codex, and Cursor. It does not open a network port.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Account access") {
                if model.accounts.isEmpty {
                    Text("Connect an email account first.").foregroundStyle(.secondary)
                } else {
                    ForEach(model.accounts) { account in
                        Toggle(account.email, isOn: Binding(
                            get: { allowedAccountIDs.contains(account.id.uuidString) },
                            set: { checked in
                                if checked { allowedAccountIDs.insert(account.id.uuidString) }
                                else { allowedAccountIDs.remove(account.id.uuidString) }
                                UserDefaults.standard.set(Array(allowedAccountIDs), forKey: "mcpAllowedAccountIDs")
                            }
                        ))
                    }
                }
                Text("Only checked accounts are visible to connected AI clients. Reply drafts can be saved to the provider's Drafts folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Mail-changing actions") {
                Toggle("Allow connected AI clients to send replies and change mail", isOn: Binding(
                    get: { writeEnabled },
                    set: { value in writeEnabled = value; UserDefaults.standard.set(value, forKey: "mcpWriteEnabled") }
                )).disabled(!enabled)
                Text("When enabled, clients can send replies, change read status, and move mail in selected accounts. Only enable for clients you trust; AckMail cannot verify that a client obtained your approval.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Connect an AI client") {
                Picker("Client", selection: $client) {
                    Text("Codex").tag("Codex")
                    Text("Claude").tag("Claude")
                    Text("Cursor").tag("Cursor")
                }
                Text("Copy the server entry and paste it into this client's MCP configuration. Restart the client after saving.")
                    .font(.caption).foregroundStyle(.secondary)
                Text(configurationSnippet)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Button(copied ? "Copied" : "Copy MCP configuration") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(configurationSnippet, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }
                .disabled(!enabled || allowedAccountIDs.isEmpty)
            }
        }
        .formStyle(.grouped)
    }

    private var configurationSnippet: String {
        switch client {
        case "Codex":
            let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return """
            [mcp_servers.ackmail]
            command = "\(escaped)"
            args = ["--mcp"]
            """
        case "Claude":
            return jsonSnippet(rootKey: "mcpServers")
        default:
            return jsonSnippet(rootKey: "mcpServers")
        }
    }

    private func jsonSnippet(rootKey: String) -> String {
        let object: [String: Any] = [rootKey: ["ackmail": ["command": command, "args": ["--mcp"]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }
}
