import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import Darwin

final class MCPHandshakeOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = Data()
    private var exceeded = false
    func append(_ chunk: Data, limit: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard bytes.count + chunk.count <= limit else { exceeded = true; return false }
        bytes.append(chunk)
        return true
    }
    func snapshot() -> (Data, Bool) {
        lock.lock(); defer { lock.unlock() }
        return (bytes, exceeded)
    }
}


enum MCPHandshakeProbe {
    static func run(exePath: String, timeout: TimeInterval = 10) -> (Bool, String) {
                guard FileManager.default.isExecutableFile(atPath: exePath) else {
                    return (false, "Executable not found at \(exePath)")
                }
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exePath)
                p.arguments = ["--mcp"]
                let stdinPipe = Pipe()
                let stdoutPipe = Pipe()
                p.standardInput = stdinPipe
                p.standardOutput = stdoutPipe
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    let output = MCPHandshakeOutput()
                    let readDone = DispatchSemaphore(value: 0)
                    DispatchQueue.global(qos: .userInitiated).async {
                        defer { readDone.signal() }
                        let handle = stdoutPipe.fileHandleForReading
                        while let chunk = try? handle.read(upToCount: 65536), !chunk.isEmpty {
                            if !output.append(chunk, limit: 2 * 1024 * 1024) {
                                if p.isRunning { p.terminate() }
                                return
                            }
                        }
                    }
                    let initReq = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\",\"capabilities\":{},\"clientInfo\":{\"name\":\"ackmail-test\",\"version\":\"1.0\"}}}\n"
                    let listReq = "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\",\"params\":{}}\n"
                    stdinPipe.fileHandleForWriting.write(Data((initReq + listReq).utf8))
                    try? stdinPipe.fileHandleForWriting.close()
                    let deadline = ProcessInfo.processInfo.systemUptime + timeout
                    while p.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                    if p.isRunning {
                        p.terminate()
                        let grace = ProcessInfo.processInfo.systemUptime + 0.5
                        while p.isRunning && ProcessInfo.processInfo.systemUptime < grace { Thread.sleep(forTimeInterval: 0.05) }
                        if p.isRunning { _ = Darwin.kill(p.processIdentifier, SIGKILL) }
                    }
                    guard readDone.wait(timeout: .now() + 2) == .success else {
                        return (false, "Server output did not close")
                    }
                    let (collected, exceeded) = output.snapshot()
                    guard !exceeded else { return (false, "Server response exceeded the size limit") }
                    let lines = String(decoding: collected, as: UTF8.self).components(separatedBy: .newlines).filter { !$0.isEmpty }
                    var toolCount = 0
                    for line in lines {
                        if let d = line.data(using: .utf8),
                           let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                           obj["jsonrpc"] as? String == "2.0",
                           obj["id"] as? Int == 2,
                           let res = obj["result"] as? [String: Any],
                           let tools = res["tools"] as? [[String: Any]] {
                            toolCount = tools.count
                        }
                    }
                    if toolCount > 0 {
                        return (true, "Handshake OK · \(toolCount) MCP tools ready")
                    }
                    return (false, "Server exited without returning tools")
                } catch {
                    return (false, error.localizedDescription)
                }
    }
}

// MARK: - Modern Settings Design System

private struct SettingsPageContainer<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .tracking(-0.3)
                        .foregroundStyle(Color.primary)
                    Text(LocalizedStringKey(subtitle))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.bottom, 2)

                content()
            }
            .padding(.horizontal, 32)
            .padding(.top, 26)
            .padding(.bottom, 38)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.sidebar)
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var badge: String? = nil
    var badgeColor: Color = Theme.accent
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    if let subtitle {
                        Text(LocalizedStringKey(subtitle))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer(minLength: 8)
                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(badgeColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badgeColor.opacity(0.12), in: Capsule())
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Rectangle().fill(Theme.hairline.opacity(0.75)).frame(height: 1)

            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// Debounced multi-line editor that avoids firing @AppStorage / AppModel invalidations on every keystroke
/// and hides the inner NSTextView scroll background so outer ScrollView scrolling stays at 120fps.
private struct SettingsTextArea: View {
    @Binding var text: String
    var height: CGFloat = 72
    var fontSize: CGFloat = 12.5
    @State private var draft = ""
    @State private var commitTask: Task<Void, Never>?

    var body: some View {
        TextEditor(text: $draft)
            .font(.system(size: fontSize))
            .scrollContentBackground(.hidden)
            .frame(height: height)
            .padding(6)
            .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline))
            .onAppear { draft = text }
            .onChange(of: text) { _, updated in
                if updated != draft { draft = updated }
            }
            .onChange(of: draft) { _, updated in
                commitTask?.cancel()
                commitTask = Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    if text != updated { text = updated }
                }
            }
            .onDisappear {
                commitTask?.cancel()
                if text != draft { text = draft }
            }
    }
}

private struct SettingsRailRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let selected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Button {
            if reduceMotion { action() }
            else { withAnimation(.easeOut(duration: 0.14)) { action() } }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? .white : tint)
                    .frame(width: 24, height: 24)
                    .background(selected ? tint : tint.opacity(hovered ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(LocalizedStringKey(title))
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected || hovered ? Color.primary : Color.primary.opacity(0.84))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6.5)
            .background(
                selected ? Theme.accent.opacity(0.11) : (hovered ? Theme.selected.opacity(0.65) : Color.clear),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if reduceMotion { hovered = inside }
            else { withAnimation(.easeOut(duration: 0.12)) { hovered = inside } }
        }
    }
}

private struct SettingsDivider: View {
    var body: some View {
        Rectangle().fill(Theme.hairline.opacity(0.7)).frame(height: 1)
    }
}

private struct SettingsToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var disabled: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(disabled ? Theme.secondary : Color.primary)
                if let subtitle {
                    Text(LocalizedStringKey(subtitle))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .accessibilityLabel(Text(LocalizedStringKey(title)))
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
        }
    }
}

// MARK: - Main Settings View

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var section: Pane = .general
    @State private var contactsAccessStatus: String?
    @State private var backupStatus: String?
    @State private var accountRemovalError: String?
    @State private var launchAtLoginEnabled = false
    @State private var accountSignaturesCache: [String: String] = [:]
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
    @State private var signatureAccountID = "default"
    @AppStorage("notchQuickReply") private var notchQuickReply = true
    @AppStorage("autoArchiveVerificationCodes") private var autoArchiveVerificationCodes = true
    @AppStorage("osNotificationsEnabled") private var osNotificationsEnabled = false
    @State private var osNotificationStatus: String?
    @AppStorage("ackmail.translationTerms") private var translationTerms = ""
    @AppStorage("ackmail.undoSendSeconds") private var undoSendSeconds = 10
    @AppStorage("ackmail.requestReadReceipts") private var requestReadReceipts = false

    enum Pane: String, CaseIterable, Identifiable {
        case general, accounts, assistant, mcp, notch, connections, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .accounts: return "Accounts"
            case .assistant: return "AckAI"
            case .mcp: return "MCP Access"
            case .notch: return "Notch & Alerts"
            case .connections: return "Connections"
            case .about: return "About"
            }
        }
        var symbol: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .accounts: return "person.2.fill"
            case .assistant: return "sparkles"
            case .mcp: return "point.3.connected.trianglepath.dotted"
            case .notch: return "bell.badge.fill"
            case .connections: return "network"
            case .about: return "info.circle.fill"
            }
        }
        var tint: Color {
            switch self {
            case .general: return Color(red: 0.38, green: 0.44, blue: 0.54)
            case .accounts: return Theme.accent
            case .assistant: return Color(red: 0.52, green: 0.34, blue: 0.94)
            case .mcp: return Color(red: 0.14, green: 0.64, blue: 0.56)
            case .notch: return Color(red: 0.95, green: 0.55, blue: 0.18)
            case .connections: return Color(red: 0.22, green: 0.56, blue: 0.88)
            case .about: return Color(red: 0.46, green: 0.48, blue: 0.52)
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Settings Rail
            VStack(alignment: .leading, spacing: 0) {
                Text("Settings")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 16)
                    .padding(.top, 22)
                    .padding(.bottom, 14)

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        railSection("WORKSPACE")
                        railRow(.general)
                        railRow(.accounts)
                        railRow(.assistant)
                        railRow(.mcp)

                        railSection("SYSTEM")
                        railRow(.notch)
                        railRow(.connections)
                        railRow(.about)
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 214)
            .frame(maxHeight: .infinity)
            .background(Theme.canvas)

            Rectangle().fill(Theme.hairline.opacity(0.8)).frame(width: 1)

            // Right Detail Pane
            Group {
                switch section {
                case .general: generalPane
                case .accounts: accountsPane
                case .assistant: AssistantSettingsView(model: model)
                case .mcp: MCPSettingsView(model: model)
                case .notch: notchPane
                case .connections: ConnectionAuditView()
                case .about: aboutPane
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.sidebar)
    }

    private func railSection(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.85)
            .foregroundStyle(Theme.secondary.opacity(0.72))
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func railRow(_ pane: Pane) -> some View {
        SettingsRailRow(
            title: pane.title,
            symbol: pane.symbol,
            tint: pane.tint,
            selected: section == pane
        ) {
            section = pane
        }
    }

    // MARK: - General Pane

    private var generalPane: some View {
        SettingsPageContainer(title: "General", subtitle: "Appearance, language, mail behavior, signatures, and local backups.") {
            SettingsCard(title: "Appearance & Language", subtitle: "Customize how AckMail looks and translates.") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Theme").font(.system(size: 13, weight: .medium))
                        Text("Applies to the main window and menu-bar popover.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Picker("Theme", selection: $appearanceTheme) {
                        ForEach(AppearanceTheme.allCases) { theme in
                            Text(LocalizedStringKey(theme.title)).tag(theme.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }
                SettingsDivider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("App language").font(.system(size: 13, weight: .medium))
                        Text("Changes the interface language; emails keep their original language.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Picker("App language", selection: $appLanguage) {
                        Text("Follow System").tag("system")
                        Text("English").tag("en")
                        Text("Español").tag("es")
                        Text("Deutsch").tag("de")
                        Text("हिन्दी").tag("hi")
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }
                SettingsDivider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Translation glossary (optional)")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("Terms kept verbatim when translating emails (one per line, or source = preferred).")
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    SettingsTextArea(text: $translationTerms, height: 62, fontSize: 12)
                }
            }

            SettingsCard(title: "Mail & Delivery", subtitle: "Control send delays, images, follow-ups, and startup.") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Undo Send delay").font(.system(size: 13, weight: .medium))
                        Text("Gives you a brief window to cancel outgoing emails before dispatch.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Picker("Undo Send", selection: $undoSendSeconds) {
                        Text("Off").tag(0)
                        ForEach([5, 10, 15, 20, 30], id: \.self) { s in Text("\(s) seconds").tag(s) }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                SettingsDivider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Waiting-for-reply window").font(.system(size: 13, weight: .medium))
                        Text("Surface unanswered sent emails after this many days.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Picker("Follow-up days", selection: $model.followUpDays) {
                        ForEach([1, 2, 3, 5, 7, 14], id: \.self) { d in Text("\(d) day\(d == 1 ? "" : "s")").tag(d) }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                SettingsDivider()
                SettingsToggleRow(title: "Load remote images in emails", subtitle: "May notify senders when an email is opened.", isOn: $model.allowImages)
                SettingsDivider()
                SettingsToggleRow(title: "Request read receipts by default", isOn: $requestReadReceipts)
                SettingsDivider()
                SettingsToggleRow(title: "Open AckMail at login", isOn: Binding(
                    get: { launchAtLoginEnabled },
                    set: { newValue in
                        launchAtLoginEnabled = newValue
                        model.launchAtLogin = newValue
                    }
                ))
            }
            .task {
                let enabled = await Task.detached(priority: .utility) {
                    SMAppService.mainApp.status == .enabled
                }.value
                launchAtLoginEnabled = enabled
                accountSignaturesCache = (try? JSONDecoder().decode([String: String].self, from: Data(accountSignaturesJSON.utf8))) ?? [:]
            }

            SettingsCard(title: "Sender Logos & Photos", subtitle: "Resolve company icons, Contacts photos, and Gravatar avatars.") {
                SettingsToggleRow(title: "Show company & sender logos", subtitle: "Uses keyless domain favicons cached locally on this Mac.", isOn: $useBrandLogos)
                SettingsDivider()
                SettingsToggleRow(title: "Allow Gravatar sender photos", subtitle: "Falls back to Gravatar for personal addresses like Gmail or Outlook.", isOn: $useGravatarPhotos)
                SettingsDivider()
                SettingsToggleRow(title: "Use macOS Contacts photos", subtitle: contactsAccessStatus ?? "Matches local Contacts portraits when permission is granted.", isOn: Binding(
                    get: { useContactPhotos },
                    set: { enabled in
                        if !enabled {
                            useContactPhotos = false
                            NotificationCenter.default.post(name: .ackmailContactsAccessChanged, object: nil)
                        } else {
                            ContactPhotoStore.requestAccess { granted, error in
                                useContactPhotos = granted
                                NotificationCenter.default.post(name: .ackmailContactsAccessChanged, object: nil)
                                contactsAccessStatus = granted ? "Contacts access granted." : (error ?? "Grant access in System Settings → Privacy & Security → Contacts.")
                            }
                        }
                    }
                ))
            }

            SettingsCard(title: "Email Signatures", subtitle: "Automatically appended when composing or replying.") {
                HStack {
                    Text("Signature for").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("Signature for", selection: $signatureAccountID) {
                        Text("All accounts (default)").tag("default")
                        ForEach(model.accounts) { account in
                            Text(account.email).tag(account.id.uuidString)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
                SettingsTextArea(text: currentSignatureBinding, height: 84, fontSize: 12.5)
            }

            SettingsCard(title: "Backup & Restore", subtitle: "Back up accounts, settings, AI history, snoozes, reminders, and scheduled sends (no passwords or downloaded message bodies).") {
                HStack(spacing: 10) {
                    Button("Create backup…") { exportBackup() }
                        .buttonStyle(.borderedProminent)
                    Button("Restore backup…") { importBackup() }
                        .buttonStyle(.bordered)
                    Spacer()
                }
                if let backupStatus {
                    Text(backupStatus)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    private var currentSignatureBinding: Binding<String> {
        Binding(
            get: {
                if signatureAccountID == "default" { return mailSignature }
                return accountSignaturesCache[signatureAccountID] ?? ""
            },
            set: { newValue in
                if signatureAccountID == "default" {
                    mailSignature = newValue
                } else {
                    accountSignaturesCache[signatureAccountID] = newValue
                    if let data = try? JSONEncoder().encode(accountSignaturesCache), let str = String(data: data, encoding: .utf8) {
                        accountSignaturesJSON = str
                    }
                }
            }
        )
    }

    private func exportBackup() {
        let warning = NSAlert()
        warning.alertStyle = .warning
        warning.messageText = "This backup is unencrypted"
        warning.informativeText = "It can contain account details, settings, assistant conversations, draft text and scheduled emails. Passwords and Keychain tokens are excluded. Anyone with this file can read its private contents. Save it only in a protected location; enable FileVault on your Mac."
        warning.addButton(withTitle: "Continue Export")
        warning.addButton(withTitle: "Cancel")
        warning.buttons[0].keyEquivalent = ""
        warning.buttons[1].keyEquivalent = "\r"
        guard warning.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AckMail-Backup.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try BackupRestore.export()
            try BackupRestore.writeExport(data, to: url)
            backupStatus = "Backup saved to \(url.lastPathComponent)."
        } catch {
            backupStatus = "Backup failed: \(error.localizedDescription)"
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            try BackupRestore.stage(data)
            backupStatus = "Backup staged. Restart AckMail to apply it."
        } catch {
            backupStatus = "Restore failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Accounts Pane

    private var accountsPane: some View {
        SettingsPageContainer(title: "Accounts", subtitle: "Manage connected mailboxes, aliases, and sync status.") {
            SettingsCard(title: "Connected Accounts", badge: "\(model.accounts.count)") {
                if model.accounts.isEmpty {
                    Text("No email accounts connected yet.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondary)
                } else {
                    ForEach(model.accounts) { account in
                        HStack(spacing: 12) {
                            ProviderMark(preset: account.preset, size: 24)
                                .frame(width: 36, height: 36)
                                .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.email)
                                    .font(.system(size: 13, weight: .semibold))
                                if account.insecureTLS {
                                    Label("Certificate validation disabled", systemImage: "lock.slash")
                                        .foregroundStyle(Theme.warning).font(.caption)
                                    Button("Enable certificate validation") { model.disableTLSException(account) }
                                        .font(.caption)
                                    Button("Review TLS exception") { model.reviewTLSException(account) }
                                        .font(.caption)
                                }
                                Text(model.liveStatus[account.id] ?? (model.errors[account.id] == nil ? "Waiting for connection" : "Sync needs attention"))
                                    .font(.caption).foregroundStyle(model.connectionNeedsAttention ? Theme.warning : Theme.secondary)
                                Text("\(account.preset.title) · \(model.loadedCount(for: account.id).formatted()) indexed · \(model.unseen[account.id] ?? 0) unread")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(model.errors[account.id] != nil ? Theme.warning : Theme.secondary)
                            }
                            Spacer()
                            Button("Remove", role: .destructive) {
                                model.actionError = nil
                                model.removeAccount(account)
                                accountRemovalError = model.actionError
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                if let accountRemovalError {
                    Text(accountRemovalError)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.warning)
                        .textSelection(.enabled)
                }
                SettingsDivider()
                HStack {
                    Button {
                        model.detail = .addAccount
                    } label: {
                        Label("Add Account", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
            }
        }
    }

    // MARK: - Notch Pane

    private var notchPane: some View {
        SettingsPageContainer(title: "Notch & Alerts", subtitle: "Configure new-mail banners, quick reply, and OTP auto-archiving.") {
            SettingsCard(title: "Notch Drop-down") {
                SettingsToggleRow(title: "Show the notch drop-down", subtitle: "Compact new-mail notification under the MacBook notch or top bar.", isOn: $model.notchEnabled)
                SettingsDivider()
                SettingsToggleRow(title: "Reply from new-mail notifications", isOn: $notchQuickReply, disabled: !model.notchEnabled)
                SettingsDivider()
                SettingsToggleRow(title: "Auto-archive verification-code emails after copying", isOn: $autoArchiveVerificationCodes, disabled: !model.notchEnabled)
                SettingsDivider()
                HStack {
                    Text("Notify for").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("Notify for", selection: $notificationAccount) {
                        Text("All accounts").tag("")
                        ForEach(model.accounts) { account in Text(account.email).tag(account.id.uuidString) }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
                SettingsDivider()
                HStack {
                    Text("Sender filter (optional)").font(.system(size: 13, weight: .medium))
                    Spacer()
                    TextField("e.g. boss@company.com", text: $notificationSender)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }
                SettingsDivider()
                SettingsToggleRow(title: "Only notify for important mail", isOn: $notificationImportantOnly)
                SettingsDivider()
                Button("Show test notification") { model.onTestNotch?() }
                    .buttonStyle(.bordered)
                    .disabled(!model.notchEnabled)
            }

            SettingsCard(title: "macOS Notification Center") {
                SettingsToggleRow(
                    title: "Deliver alerts to macOS Notification Center",
                    subtitle: "Uses your filters above and opens the message when clicked.",
                    isOn: $osNotificationsEnabled
                )
                .onChange(of: osNotificationsEnabled) { _, enabled in
                    guard enabled else { osNotificationStatus = nil; return }
                    Task { @MainActor in
                        let granted = await MailNotificationCenter.shared.requestAuthorization()
                        if !granted {
                            osNotificationStatus = "Allow AckMail in macOS System Settings → Notifications."
                        } else {
                            osNotificationStatus = "macOS Notification Center alerts enabled."
                        }
                    }
                }
                SettingsDivider()
                HStack {
                    Button("Send test OS alert") {
                        Task { @MainActor in
                            osNotificationStatus = await MailNotificationCenter.shared.deliverTestAlert()
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!osNotificationsEnabled)
                    Spacer()
                    if let osNotificationStatus {
                        Text(osNotificationStatus)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    // MARK: - About Pane

    private var aboutPane: some View {
        SettingsPageContainer(title: "About AckMail", subtitle: "Fast, local-first macOS mail with AckAI and native MCP support.") {
            SettingsCard(title: "Application") {
                HStack {
                    Text("Version").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
                SettingsDivider()
                HStack {
                    Text("Storage").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("IMAP/SMTP & SQLite FTS5, stored locally on this Mac")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                }
                SettingsDivider()
                HStack {
                    Text("AI History Encryption").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("AES-GCM (Keychain key)")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                }
            }
        }
    }
}

// MARK: - AckAI Settings Pane

private struct AssistantSettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage("ackmail.aiSmallPlanning") private var smallPlanning = false
    @AppStorage("ackmail.aiNativeTools") private var nativeTools = false
    @State private var smallModels = UserDefaults.standard.dictionary(forKey: "aiSmallModels") as? [String: String] ?? [:]
    @State private var testing = false
    @State private var testResult = ""
    @State private var historyCleared = false
    @State private var styleReset = false
    @State private var debugAuditCapture = false
    @State private var confirmReceiptDeletion = false
    @State private var receiptStatus = ""

    var body: some View {
        SettingsPageContainer(title: "AckAI", subtitle: "Configure AI engines, autonomy tiers, background agent, usage caps, and privacy.") {
            SettingsCard(title: "AI Engine & API Keys", subtitle: "Direct APIs stream fastest; CLI tools are advanced options.") {
                HStack {
                    Text("Active engine").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("Engine", selection: $model.aiEngine) {
                        Text("Automatic (Direct API → CLI)").tag(Optional<Assistant.Engine>.none)
                        ForEach(Assistant.Engine.allCases) { eng in
                            Text("\(eng.title) · \(eng.speedBadge)").tag(Optional(eng))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 280)
                }
                SettingsDivider()
                ForEach([Assistant.Engine.anthropicAPI, .openAIAPI, .geminiAPI], id: \.self) { eng in
                    APIKeyRow(engine: eng)
                }
                SettingsDivider()
                HStack(spacing: 10) {
                    Button(testing ? "Testing…" : "Test active engine") { runTest() }
                        .buttonStyle(.borderedProminent)
                        .disabled(testing)
                    if !testResult.isEmpty {
                        Text(testResult)
                            .font(.system(size: 11.5))
                            .foregroundStyle(testResult.hasPrefix("Works") ? Color(red: 0.16, green: 0.68, blue: 0.44) : Theme.warning)
                            .lineLimit(2)
                    }
                    Spacer()
                }
            }

            SettingsCard(title: "Model Routing", subtitle: "Optional small-model planning; real-provider answer quality is not yet benchmarked. Native approvals still apply.") {
                SettingsToggleRow(title: "Native API tools (experimental)", subtitle: "Off by default. Uses provider-native schemas for API engines and registry validation for CLI tools. API mode uses the selected large model without token streaming; small-model planning is suspended. Quality and latency are not certified.", isOn: $nativeTools)
                    .onChange(of:nativeTools) { _, enabled in if !enabled { model.chat.stop() } }
                SettingsToggleRow(title: "Use a small model for planning and read-only rounds", subtitle: "Escalates to the selected large model on malformed tool output or an explicit confidence fallback. Off by default.", isOn: $smallPlanning)
                if smallPlanning, let engine = model.aiEngine ?? Assistant.preferred {
                    TextField("Small model ID (optional)", text: Binding(
                        get: { smallModels[engine.rawValue] ?? "" },
                        set: { smallModels[engine.rawValue] = $0; UserDefaults.standard.set(smallModels,forKey:"aiSmallModels") }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Text("APIs use their small-model default. CLI providers keep the selected model unless a small model ID is configured.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                }
            }

            SettingsCard(title: "Approval & Local Reminders", subtitle: "All mail changes require your approval. AckAI works on the tasks you request; automatic triage and pre-drafting are not available in this release.") {
                SettingsToggleRow(title: "Commitment extraction from sent mail", subtitle: "Local phrase matching suggests reminders; no email is sent or changed.", isOn: Binding(
                    get: { ProactiveInboxEngine.commitmentsEnabled },
                    set: { UserDefaults.standard.set($0, forKey: "ackmail.bg.commitments") }
                ))
            }

            SettingsCard(title: "Usage, Cost Cap & Audit", subtitle: "All model calls pass through AIUsageTracker.") {
                let today = AIUsageTracker.shared.todayBucket()
                let budget = AIUsageTracker.shared.checkBudget()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(today.totalCalls) calls today (\(today.totalBackgroundCalls) background)")
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(today.totalTokensIn.formatted()) tokens in · \(today.totalTokensOut.formatted()) tokens out")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Text(String(format: "$%.4f / $%.2f", today.totalCostUSD, AIUsageTracker.shared.dailyCapUSD()))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle({
                            if case .exceeded = budget { return Color.red }
                            if case .warning80 = budget { return Theme.warning }
                            return Theme.accent
                        }())
                }
                SettingsDivider()
                HStack {
                    Text("Daily AI cost cap").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("Cost cap", selection: Binding(
                        get: { AIUsageTracker.shared.dailyCapUSD() },
                        set: { UserDefaults.standard.set($0, forKey: "ackmail.aiDailyCostCapUSD") }
                    )) {
                        Text("$1.00 / day").tag(1.0)
                        Text("$5.00 / day").tag(5.0)
                        Text("$10.00 / day").tag(10.0)
                        Text("$25.00 / day").tag(25.0)
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                SettingsDivider()
                SettingsToggleRow(title: "Debug prompt capture (15 minutes)", subtitle: "Off by default. Captures sensitive prompts in memory only; expires automatically and clears when disabled.", isOn: Binding(
                    get: { debugAuditCapture && PromptAuditLog.shared.debugCaptureEnabled },
                    set: { debugAuditCapture = $0; if $0 { PromptAuditLog.shared.enableDebugCapture() } else { PromptAuditLog.shared.disableDebugCapture() } }
                ))
                let auditEntries = PromptAuditLog.shared.recent()
                DisclosureGroup("What was sent to the model (\(auditEntries.count) recent turns)") {
                    if auditEntries.isEmpty {
                        Text("No AckAI turns recorded in this session yet.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).padding(.top, 4)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(auditEntries.prefix(5)) { entry in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(entry.timestamp.formatted(date: .omitted, time: .shortened)) · \(entry.engine) (\(entry.model)) · redacted: \(entry.redactedSecretsCount)")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(String(entry.userPayload.prefix(260)))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(3)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                        .padding(.top, 6)
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
            }

            SettingsCard(title: "Privacy & Standing Instructions", subtitle: "API keys, OTPs, and temp passwords are automatically redacted before cloud model calls.") {
                SettingsToggleRow(
                    title: "Let AckAI read full message bodies",
                    subtitle: "Off by default on fresh installs. Enable when you want AckAI to read full email and attachment text.",
                    isOn: $model.assistantReadsBodies
                )
                SettingsDivider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Standing instructions").font(.system(size: 12.5, weight: .medium))
                    SettingsTextArea(text: $model.assistantInstructions, height: 76, fontSize: 12.5)
                }
                SettingsDivider()
                HStack(spacing: 10) {
                    Button(historyCleared ? "History cleared" : "Clear AckAI history", role: .destructive) {
                        model.chat.clearHistory()
                        historyCleared = model.chat.historyError == nil
                    }
                    .buttonStyle(.bordered)
                    Button("Reset AI provider consent") { AIConsentStore.revokeAll() }
                        .buttonStyle(.bordered)
                    Button(styleReset ? "Style reset" : "Reset writing style") {
                        VoiceAndMemoryStore.shared.resetStyle()
                        styleReset = true
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
                SettingsDivider()
                VStack(alignment: .leading, spacing: 7) {
                    Text("Action recovery records").font(.system(size: 12.5, weight: .medium))
                    Text("Encrypted records are scoped to selected AckAI accounts. Removing records also removes their duplicate protection.")
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    HStack {
                        Button("Remove completed records older than 30 days") {
                            receiptStatus = model.chat.manageReceipts(clearAll: false) ?? "Older completed records removed."
                        }.buttonStyle(.bordered).disabled(model.chat.busy)
                        Button("Clear action records", role: .destructive) { confirmReceiptDeletion = true }
                            .buttonStyle(.bordered).disabled(model.chat.busy)
                    }
                    if !receiptStatus.isEmpty { Text(receiptStatus).font(.system(size: 11)).foregroundStyle(Theme.secondary) }
                }
            }
        }
        .alert("Clear action records?", isPresented: $confirmReceiptDeletion) {
            Button("Cancel", role: .cancel) { }
            Button("Clear records", role: .destructive) {
                receiptStatus = model.chat.manageReceipts(clearAll: true) ?? "Action records cleared."
            }
        } message: {
            Text("This removes recovery history and duplicate protection for the selected AckAI accounts. Check queued or uncertain actions before continuing.")
        }
    }

    private func runTest() {
        testing = true; testResult = ""
        Task {
            do {
                let reply = try await Assistant.run("Reply with OK.", engine: model.aiEngine, timeout: 25, purpose: "settings_test", tier: .small)
                testResult = "Works: \(reply.prefix(60))"
            } catch {
                testResult = error.localizedDescription
            }
            testing = false
        }
    }
}

private struct APIKeyRow: View {
    let engine: Assistant.Engine
    @State private var key = ""
    @State private var hasSavedKey = false
    @State private var status = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(engine.title)
                    .font(.system(size: 12.5, weight: .semibold))
                if hasSavedKey {
                    Text("Saved in Keychain")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 0.16, green: 0.68, blue: 0.44))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(red: 0.16, green: 0.68, blue: 0.44).opacity(0.12), in: Capsule())
                }
                Spacer()
                SecureField("Paste API key…", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                Button("Save") { save() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if hasSavedKey {
                    Button("Clear", role: .destructive) {
                        if let id = engine.apiKeyID { Keychain.delete(id) }
                        hasSavedKey = false; status = "Removed"
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }
            if !status.isEmpty {
                Text(status).font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
            }
        }
        .task {
            let keyID = engine.apiKeyID
            let exists = await Task.detached(priority: .utility) {
                keyID.map(Keychain.exists) ?? false
            }.value
            hasSavedKey = exists
        }
    }

    private func save() {
        let val = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !val.isEmpty, let id = engine.apiKeyID else { return }
        do {
            try Keychain.set(val, for: id)
            key = ""; hasSavedKey = true; status = "Saved securely in macOS Keychain."
        } catch { status = error.localizedDescription }
    }
}

// MARK: - Redesigned MCP Access & Connect with Agents

struct MCPSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var allowedAccountIDs = Set(UserDefaults.standard.stringArray(forKey: "mcpAllowedAccountIDs") ?? [])
    @State private var enabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
    @State private var writeEnabled = MCPWriteAccessPolicy.isEnabled()
    @State private var selectedAgent: MCPAgentClient = .claudeCode
    @State private var copiedConfig = false
    @State private var copiedPrompt = false
    @State private var testingMCP = false
    @State private var testStatus: (ok: Bool, text: String)?
    @State private var installStatus: String?

    enum MCPAgentClient: String, CaseIterable, Identifiable {
        case claudeCode = "Claude Code"
        case claudeDesktop = "Claude Desktop"
        case cursor = "Cursor"
        case codex = "Codex"
        case antigravity = "Antigravity / Gemini"
        var id: String { rawValue }
    }

    private let successTint = Color(red: 0.16, green: 0.68, blue: 0.44)
    private static let cachedCommand: String = {
        let bundlePath = Bundle.main.executableURL?.path ?? ""
        if !bundlePath.isEmpty && FileManager.default.isExecutableFile(atPath: bundlePath) {
            return bundlePath
        }
        return "\(NSHomeDirectory())/Applications/AckMail.app/Contents/MacOS/AckMail"
    }()
    private var command: String { Self.cachedCommand }

    private var readyToConnect: Bool { enabled && !allowedAccountIDs.isEmpty }

    var body: some View {
        SettingsPageContainer(
            title: "MCP Access",
            subtitle: "Connect Claude, Cursor, Codex, Antigravity, or any MCP-compatible agent directly to your local AckMail inbox."
        ) {
            // 1. Server Status & Master Toggle
            SettingsCard(
                title: "Local Mail MCP Server",
                subtitle: "Runs locally over stdio (`--mcp`). Never opens a network port.",
                badge: readyToConnect ? "Ready" : (enabled ? "Select an account" : "Disabled"),
                badgeColor: readyToConnect ? successTint : Theme.secondary
            ) {
                SettingsToggleRow(
                    title: "Enable AckMail MCP server",
                    subtitle: "Exposes fast local FTS5 search (`search_local`), inbox listing, reading, and drafting to connected agents.",
                    isOn: Binding(
                        get: { enabled },
                        set: { value in
                            enabled = value
                            UserDefaults.standard.set(value, forKey: "mcpEnabled")
                            // Auto-select all connected accounts on first enable so users connect seamlessly
                            if value && allowedAccountIDs.isEmpty && !model.accounts.isEmpty {
                                let allIDs = Set(model.accounts.map { $0.id.uuidString })
                                allowedAccountIDs = allIDs
                                UserDefaults.standard.set(Array(allIDs), forKey: "mcpAllowedAccountIDs")
                            }
                        }
                    )
                )
                SettingsDivider()
                HStack(spacing: 10) {
                    Button {
                        runLiveMCPHandshakeTest()
                    } label: {
                        HStack(spacing: 6) {
                            if testingMCP { ProgressView().controlSize(.mini) }
                            else { Image(systemName: "bolt.horizontal.circle.fill") }
                            Text(testingMCP ? "Testing handshake…" : "Test MCP server")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(testingMCP)

                    if let status = testStatus {
                        HStack(spacing: 5) {
                            Image(systemName: status.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(status.ok ? successTint : Theme.warning)
                            Text(status.text)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(status.ok ? successTint : Theme.warning)
                        }
                    }
                    Spacer()
                }
            }

            // 2. Connect with Agents (One-Click Prompt + Per-Client Config)
            SettingsCard(
                title: "Connect with Agents",
                subtitle: "Easiest way: copy the setup prompt and paste it into any AI agent, or copy the exact config for your client."
            ) {
                // One-Click Agent Setup Prompt
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Easy setup prompt (works in any AI agent)", systemImage: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(agentSetupPrompt, forType: .string)
                            copiedPrompt = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { copiedPrompt = false }
                        } label: {
                            Label(copiedPrompt ? "Copied prompt!" : "Copy Agent Prompt", systemImage: copiedPrompt ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    Text(agentSetupPrompt)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.primary.opacity(0.85))
                        .textSelection(.enabled)
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(0.18)))
                }

                SettingsDivider()

                // Direct Client Configuration Tabs
                VStack(alignment: .leading, spacing: 10) {
                    Text("Or configure a client directly")
                        .font(.system(size: 12.5, weight: .semibold))
                    Picker("Agent client", selection: $selectedAgent) {
                        ForEach(MCPAgentClient.allCases) { client in
                            Text(client.rawValue).tag(client)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(clientInstruction)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)

                    Text(configurationSnippet)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))

                    HStack(spacing: 10) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(configurationSnippet, forType: .string)
                            copiedConfig = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedConfig = false }
                        } label: {
                            Label(copiedConfig ? "Copied!" : "Copy configuration", systemImage: copiedConfig ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.bordered)

                        if selectedAgent == .claudeDesktop {
                            Button {
                                installInClaudeDesktop()
                            } label: {
                                Label("Auto-install in Claude Desktop", systemImage: "wand.and.stars")
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        if let installStatus {
                            Text(installStatus)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(successTint)
                        }
                        Spacer()
                    }
                }
            }

            // 3. Account Scope
            SettingsCard(
                title: "Account Scope",
                subtitle: "Choose which mailboxes connected MCP agents can access.",
                badge: "\(allowedAccountIDs.count) of \(model.accounts.count)"
            ) {
                if model.accounts.isEmpty {
                    Text("Connect an email account first in Settings → Accounts.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                } else {
                    ForEach(model.accounts) { account in
                        HStack(spacing: 11) {
                            ProviderMark(preset: account.preset, size: 20)
                                .frame(width: 30, height: 30)
                                .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(account.email).font(.system(size: 13, weight: .medium))
                                Text(account.preset.title).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { allowedAccountIDs.contains(account.id.uuidString) },
                                set: { checked in
                                    if checked { allowedAccountIDs.insert(account.id.uuidString) }
                                    else { allowedAccountIDs.remove(account.id.uuidString) }
                                    UserDefaults.standard.set(Array(allowedAccountIDs), forKey: "mcpAllowedAccountIDs")
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                    }
                }
            }

            // 4. Write Permissions
            SettingsCard(title: "Permissions", subtitle: "Read and search work when MCP is enabled. Changes require this permission and native approval.") {
                SettingsToggleRow(
                    title: "Allow agent write requests",
                    subtitle: "AckMail asks for native approval for each draft, send, move, or read-status change.",
                    isOn: Binding(
                        get: { writeEnabled },
                        set: { value in
                            if value {
                                let warning = NSAlert()
                                warning.alertStyle = .critical
                                warning.messageText = "Allow agents to request mail changes?"
                                warning.informativeText = "Enabled MCP clients can request drafts, replies, moves, and read-status changes for selected accounts. AckMail will show a separate native approval for each action. A client-supplied confirmation flag does not approve an action."
                                warning.addButton(withTitle: "Allow Requests")
                                warning.addButton(withTitle: "Cancel")
                                warning.buttons[0].keyEquivalent = ""
                                warning.buttons[1].keyEquivalent = "\r"
                                guard warning.runModal() == .alertFirstButtonReturn else { return }
                            }
                            writeEnabled = value
                            UserDefaults.standard.set(value, forKey: MCPWriteAccessPolicy.key)
                        }
                    ),
                    disabled: !enabled
                )
            }
        }
    }

    private var agentSetupPrompt: String {
        """
        Please add the AckMail local stdio MCP server to my MCP configuration so you can search and read my emails:
        - Server name: ackmail
        - Command: \(command)
        - Args: ["--mcp"]
        After adding it, verify the connection by calling the `list_accounts` tool from `ackmail`.
        """
    }

    private var clientInstruction: String {
        switch selectedAgent {
        case .claudeCode: return "Run this one-line command in your terminal to register AckMail with Claude Code:"
        case .claudeDesktop: return "Add to ~/Library/Application Support/Claude/claude_desktop_config.json (or click Auto-install below):"
        case .cursor: return "Add to ~/.cursor/mcp.json (or .cursor/mcp.json in your project) and reload Cursor:"
        case .codex: return "Add to ~/.codex/config.toml and restart Codex:"
        case .antigravity: return "Add to your Antigravity / Gemini MCP servers config JSON:"
        }
    }

    private var configurationSnippet: String {
        switch selectedAgent {
        case .claudeCode:
            return "claude mcp add ackmail -- \"\(command)\" --mcp"
        case .codex:
            let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return """
            [mcp_servers.ackmail]
            command = "\(escaped)"
            args = ["--mcp"]
            """
        case .claudeDesktop, .cursor, .antigravity:
            let object: [String: Any] = ["mcpServers": ["ackmail": ["command": command, "args": ["--mcp"]]]]
            guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
                  let text = String(data: data, encoding: .utf8) else { return "" }
            return text
        }
    }

    private func installInClaudeDesktop() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Claude", isDirectory: true)
        let url = dir.appendingPathComponent("claude_desktop_config.json")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var root: [String: Any] = [:]
            if FileManager.default.fileExists(atPath: url.path) {
                let existing = try Data(contentsOf: url)
                guard let parsed = try JSONSerialization.jsonObject(with: existing) as? [String: Any] else {
                    installStatus = "Existing Claude Desktop config is not a JSON object; refusing to overwrite it."
                    return
                }
                root = parsed
            }
            var servers = root["mcpServers"] as? [String: Any] ?? [:]
            servers["ackmail"] = ["command": command, "args": ["--mcp"]]
            root["mcpServers"] = servers
            let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            try PrivateFileStore.writeAtomically(out, to: url)
            installStatus = "Installed! Restart Claude Desktop to connect."
        } catch {
            installStatus = "Could not write config: \(error.localizedDescription)"
        }
    }

    private func runLiveMCPHandshakeTest() {
        testingMCP = true
        testStatus = nil
        let exePath = command
        Task.detached(priority: .userInitiated) {
            let result = MCPHandshakeProbe.run(exePath: exePath)
            await MainActor.run {
                testingMCP = false
                testStatus = result
            }
        }
    }
}
