import AppKit
import SwiftUI

/// A compact, independent menu-bar surface; the hardware notch has its own controller and view.
struct MenuPopover: View {
    @ObservedObject var model: AppModel
    @AppStorage("appearanceTheme") private var appearanceTheme = "system"
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @State private var accountFilter: UUID?
    @State private var activeReplyID: String?
    let screenHeight: CGFloat
    let openMain: () -> Void
    let dismiss: () -> Void
    let onComposerExpanded: (Bool) -> Void

    /// Size the menu for its contents, bounded by the display it will open on.
    static func preferredHeight(model: AppModel, screenHeight: CGFloat, composerExpanded: Bool = false) -> CGFloat {
        let messageCount = min(model.popoverUnread.count, 5)
        let desired = (model.accounts.isEmpty ? 200 : max(190, 124 + CGFloat(messageCount) * 88))
            + ((model.actionError ?? model.errors.values.first) == nil ? 0 : 30)
            + (composerExpanded ? 190 : 0)
        return min(desired, max(160, screenHeight - 48))
    }

    private var currentHeight: CGFloat {
        Self.preferredHeight(model: model, screenHeight: screenHeight, composerExpanded: activeReplyID != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                BrandLogo(size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AckMail").font(.system(size: 15, weight: .bold))
                    Text(model.totalUnread == 0 ? "All caught up" : "\(model.totalUnread.formatted()) unread")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if model.accounts.count > 1 {
                    Menu {
                        Button("All accounts") { accountFilter = nil }
                        ForEach(model.accounts) { account in
                            Button(account.email) { accountFilter = account.id }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle").frame(width: 30, height: 30)
                    }.menuStyle(.borderlessButton).fixedSize().help("Filter accounts").accessibilityLabel("Filter accounts")
                }
                Button { Task { await model.refresh() } } label: {
                    Group {
                        if model.loading { ProgressView().controlSize(.small) }
                        else { Image(systemName: "arrow.clockwise") }
                    }.frame(width: 30, height: 30)
                }.buttonStyle(ReaderToolButtonStyle()).disabled(model.loading).help("Refresh mail").accessibilityLabel("Refresh mail")
            }.padding(16)
            Divider()
            if let notice = model.actionNotice {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.22, green: 0.68, blue: 0.45))
                    Text(notice).font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(Color.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(.horizontal, 12).padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if model.accounts.isEmpty {
                VStack(spacing: 8) {
                    Text("Connect an account to get started").font(.system(size: 12)).foregroundStyle(.secondary)
                    Button("Add account") { model.detail = .addAccount; openMain() }
                }.frame(maxWidth: .infinity).padding(.vertical, 26)
            } else if model.popoverUnread(for: accountFilter).isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle").font(.system(size: 24)).foregroundStyle(Theme.accent)
                    Text("No unread messages loaded").font(.system(size: 12)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 26)
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.popoverUnread(for: accountFilter).prefix(50)) { message in
                            PopoverMailRow(
                                model: model,
                                message: message,
                                expanded: activeReplyID == message.id,
                                openMain: openMain,
                                onToggleReply: {
                                    let expanded = activeReplyID != message.id
                                    withAnimation(.snappy(duration: 0.22)) {
                                        activeReplyID = expanded ? message.id : nil
                                    }
                                    onComposerExpanded(expanded)
                                },
                                onReplySent: {
                                    withAnimation(.snappy(duration: 0.22)) { activeReplyID = nil }
                                    onComposerExpanded(false)
                                    model.showActionNotice("Reply sent")
                                }
                            )
                            .id(message.id)
                        }
                    }.padding(8)
                }
                .frame(maxHeight: .infinity)
                .onChange(of: activeReplyID) { _, id in
                    guard let id else { return }
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                }
                }
            }
            Divider()
            HStack(spacing: 10) {
                Button { model.show(.inbox); openMain() } label: {
                    Label("Open inbox", systemImage: "tray")
                        .padding(.horizontal, 10).padding(.vertical, 7)
                }.buttonStyle(CompactActionStyle())
                Spacer()
                Button { model.composeNew(); openMain() } label: { Image(systemName: "square.and.pencil").frame(width: 30, height: 30) }.help("Compose").accessibilityLabel("Compose")
                Button { model.detail = .settings; openMain() } label: { Image(systemName: "gearshape").frame(width: 30, height: 30) }.help("Settings").accessibilityLabel("Settings")
            }.buttonStyle(ReaderToolButtonStyle()).font(.system(size: 12, weight: .medium)).padding(12)
            if let error = model.actionError ?? model.errors.values.first {
                Text(error).font(.system(size: 10)).foregroundStyle(Theme.warning).lineLimit(2)
                    .padding(.horizontal, 14).padding(.bottom, 10)
            }
        }
        .frame(width: 340, height: currentHeight)
        .background(Theme.isGlass ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Theme.canvas), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .id(appearanceTheme)
        .environment(\.locale, AppLanguage.locale(for: appLanguage))
        .environment(\.layoutDirection, (appLanguage == "ar" || (appLanguage == "system" && Locale.current.language.languageCode?.identifier == "ar")) ? .rightToLeft : .leftToRight)
        .preferredColorScheme(Theme.scheme(appearanceTheme))
        .animation(.easeOut(duration: 0.2), value: model.actionNotice)
    }
}

private struct PopoverMailRow: View {
    @ObservedObject var model: AppModel
    let message: MailMessage
    let expanded: Bool
    let openMain: () -> Void
    let onToggleReply: () -> Void
    let onReplySent: () -> Void
    @State private var replyText = ""
    @State private var replyError: String?
    @State private var aiGenerating = false
    @State private var sending = false
    @State private var hovering = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button {
                model.open(message)
                openMain()
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    MailAvatar(name: message.sender, email: message.fromAddr, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(message.sender).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(shortDate(message.date)).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize()
                        }
                        Text(message.subject.isEmpty ? "(No subject)" : message.subject)
                            .font(.system(size: 12)).lineLimit(1)
                        if let account = model.account(message.accountID), model.accounts.count > 1 {
                            Text(account.email).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }.padding(.horizontal, 9).padding(.top, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 3) {
                Spacer()
                if model.workingMessageIDs.contains(message.id) { ProgressView().controlSize(.small) }
                Button { model.toggleRead(message) } label: { Image(systemName: message.isRead ? "envelope.badge" : "envelope.open").frame(width: 28, height: 28) }
                    .help(message.isRead ? "Mark as unread" : "Mark as read")
                    .accessibilityLabel(message.isRead ? "Mark as unread" : "Mark as read")
                Button(action: toggleComposer) {
                    Image(systemName: expanded ? "xmark" : "arrowshape.turn.up.left").frame(width: 28, height: 28)
                }.help(expanded ? "Close reply" : "Reply").accessibilityLabel(expanded ? "Close reply" : "Reply").disabled(sending)
                Button(action: generateAIReply) { Image(systemName: "sparkles").frame(width: 28, height: 28) }
                    .help("Draft reply with AI")
                    .accessibilityLabel("Draft reply with AI")
                    .disabled(aiGenerating || sending)
                Menu {
                    Button("For one hour") { model.snooze(message, until: Date().addingTimeInterval(3600)) }
                    Button("Until tomorrow") { model.snooze(message, until: Date().addingTimeInterval(86400)) }
                } label: { Image(systemName: "moon.zzz").frame(width: 28, height: 28) }
                    .menuStyle(.borderlessButton).fixedSize().help("Snooze on this Mac").accessibilityLabel("Snooze on this Mac")
                Button { model.move(message, to: .archive) } label: { Image(systemName: "archivebox").frame(width: 28, height: 28) }
                    .disabled(!(model.folders[message.accountID]?.contains { $0.role == .archive } ?? false))
                    .help("Archive")
                    .accessibilityLabel("Archive")
            }
            .buttonStyle(ReaderToolButtonStyle()).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            .disabled(model.workingMessageIDs.contains(message.id))
            .padding(.trailing, 10).padding(.bottom, 6)

            if expanded { replyComposer.transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(expanded || hovering ? Theme.selected.opacity(0.6) : Color.clear))
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.22), value: expanded)
    }

    private var replyComposer: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Reply to \(message.sender)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer()
                Button(action: generateAIReply) {
                    Label(aiGenerating ? "Drafting…" : "Draft with AI", systemImage: "sparkles")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .buttonStyle(CompactActionStyle())
                .disabled(aiGenerating || sending)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $replyText)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .frame(height: 76)
                    .disabled(sending || aiGenerating)
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(editorFocused ? Theme.accent.opacity(0.55) : Theme.stroke))
                if replyText.isEmpty {
                    Text(LocalizedStringKey(aiGenerating ? "Writing a reply…" : "Write a reply…"))
                        .font(.system(size: 12)).foregroundStyle(.tertiary)
                    .padding(.top, 5).padding(.leading, 10).allowsHitTesting(false)
                }
            }
            if let replyError {
                Text(replyError).font(.system(size: 10)).foregroundStyle(Theme.warning).lineLimit(3).textSelection(.enabled)
            }
            HStack {
                if aiGenerating { ProgressView().controlSize(.small); Text("Drafting…").font(.system(size: 10)).foregroundStyle(Theme.secondary) }
                else { Text("To: \(message.fromAddr)").font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1) }
                Spacer()
                Button(action: sendReply) {
                    HStack(spacing: 6) {
                        if sending { ProgressView().controlSize(.small).tint(Theme.actionText) }
                        else { Image(systemName: "paperplane.fill") }
                        Text(LocalizedStringKey(sending ? "Sending…" : "Send reply"))
                    }
                }
                    .buttonStyle(PrimaryActionStyle())
                    .disabled(sending || aiGenerating || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    private func toggleComposer() {
        replyError = nil
        onToggleReply()
        if !expanded { DispatchQueue.main.async { editorFocused = true } }
        else { editorFocused = false }
    }

    private func generateAIReply() {
        if !expanded { onToggleReply() }
        replyError = nil
        aiGenerating = true
        Task {
            do {
                let bodyText = try await model.replyBodyText(for: message)
                replyText = try await model.aiReply(to: message, bodyText: bodyText, instruction: "")
                editorFocused = true
            } catch { replyError = error.localizedDescription }
            aiGenerating = false
        }
    }

    private func sendReply() {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        replyError = nil
        Task {
            do {
                try await model.quickReply(message, text: text)
                replyText = ""
                sending = false
                editorFocused = false
                onReplySent()
                Task { await model.refresh() }
                return
            } catch { replyError = error.localizedDescription }
            sending = false
        }
    }
}
