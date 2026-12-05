import SwiftUI

/// The mail cockpit: a refined, high-clarity starting point for deciding what to do next.
struct HomeView: View {
    @ObservedObject var model: AppModel
    @State private var aiAvailable = false
    @State private var dailyBrief: DailyBrief? = ProactiveInboxEngine.shared.cachedDailyBrief()
    @State private var briefLoading = false
    @State private var commitmentsRevision = 0
    @State private var askText = ""
    @State private var contentWidth: CGFloat = 1000
    @State private var showAllAttention = false
    private var twoColumn: Bool { contentWidth >= 700 }
    @FocusState private var askFocused: Bool
    private var scopedAccounts: [Account] { model.accounts.filter { model.filter == nil || $0.id == model.filter } }
    private var scopedErrors: [String] { scopedAccounts.compactMap { model.errors[$0.id] ?? model.backfillErrors[$0.id] } }
    private let successTint = Color(red: 0.16, green: 0.68, blue: 0.44)

    private var upcomingScheduled: [ScheduledMail] {
        model.scheduled
            .filter { $0.lastTried == nil && (model.filter == nil || $0.accountID == model.filter) }
            .sorted { $0.sendAt < $1.sendAt }
    }
    private var priorityUnread: [MailMessage] { showAllAttention ? model.actionableUnread : model.latestUnread }
    private var followUps: [MailMessage] { showAllAttention ? model.waitingReplies : Array(model.waitingReplies.prefix(3)) }
    private var mascotMood: MascotMood {
        if model.chat.busy { return .warm }
        let latestReply = model.chat.lines.last(where: { $0.role == .assistant })?.text ?? ""
        return MascotMood.forResponse(latestReply)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 22) {
                header
                focusSummary
                smartLabelsStrip
                if twoColumn {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 20) {
                            needsYouTodayCard
                            priorityCard
                            recentMailCard
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                        railStack(includeAI: true)
                            .frame(width: 320, alignment: .top)
                    }
                } else {
                    VStack(spacing: 20) {
                        ackAICard
                        needsYouTodayCard
                        priorityCard
                        recentMailCard
                        railStack(includeAI: false)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)
            .padding(.bottom, 40)
            .frame(maxWidth: 1340, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            GeometryReader { proxy in
                Theme.sidebar
                    .onAppear {
                        let w = proxy.size.width
                        if abs(contentWidth - w) > 4 { contentWidth = w }
                    }
                    .onChange(of: proxy.size.width) { _, width in
                        if abs(contentWidth - width) > 4 { contentWidth = width }
                    }
            }
        )
        .task(id: model.aiEngine) {
            let engine = model.aiEngine
            aiAvailable = (try? await AppModel.background(qos: .utility) { Assistant.canRun(engine) }) ?? false
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(greeting))
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .tracking(-0.4)
                    .foregroundStyle(Color.primary)
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day().locale(AppLanguage.locale(for: UserDefaults.standard.string(forKey: "ackmail.appLanguage") ?? "system"))))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 16)
            syncStatus
            Button { model.composeNew() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Compose")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(HomeActionButtonStyle(prominent: true))
            .help("Compose a new email")
        }
    }

    private var syncStatus: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill((scopedErrors.isEmpty ? successTint : Theme.warning).opacity(0.18))
                    .frame(width: 16, height: 16)
                Circle()
                    .fill(scopedErrors.isEmpty ? successTint : Theme.warning)
                    .frame(width: 7, height: 7)
            }
            Text(LocalizedStringKey(syncLabel))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.canvas, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
        .accessibilityLabel(AppLanguage.text(syncLabel))
    }

    private var syncLabel: String {
        if scopedAccounts.isEmpty { return "No account connected" }
        if !scopedErrors.isEmpty { return "Sync needs attention" }
        if model.loading { return "Syncing mail" }
        if scopedAccounts.contains(where: { model.backfilling.contains($0.id) }) { return "Indexing mail history" }
        guard scopedAccounts.allSatisfy({ model.lastAccountSync[$0.id] != nil }),
              let date = scopedAccounts.compactMap({ model.lastAccountSync[$0.id] }).min() else { return "Waiting for inbox sync" }
        return AppLanguage.format("Inbox updated %@", date.formatted(.relative(presentation: .named).locale(AppLanguage.locale(for: UserDefaults.standard.string(forKey: "ackmail.appLanguage") ?? "system"))))
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    // MARK: - KPI Metric Cards

    private var focusSummary: some View {
        HStack(spacing: 14) {
            HomeMetricTile(
                value: model.homeSnapshotReady && model.attentionSnapshotReady ? actionCount.formatted() : "—",
                label: "Need attention",
                caption: model.homeSnapshotReady && model.attentionSnapshotReady ? (actionCount == 0 ? "No recent priority items" : "Unread: 14 days · follow-ups: 21 days") : "Checking inbox…",
                symbol: "checklist",
                tint: Theme.accent
            ) { model.show(.inbox) }

            HomeMetricTile(
                value: model.homeSnapshotReady ? model.receivedTodayCount.formatted() : "—",
                label: "In inbox today",
                caption: scopedAccounts.count == 1 ? (scopedAccounts.first?.email ?? "Inbox") : "Across \(scopedAccounts.count) accounts",
                symbol: "tray.and.arrow.down.fill",
                tint: successTint
            ) { model.show(.inbox) }

            HomeMetricTile(
                value: upcomingScheduled.count.formatted(),
                label: upcomingScheduled.isEmpty ? "Scheduled sends" : "Scheduled to send",
                caption: upcomingScheduled.first.map { "Next \($0.sendAt.formatted(date: .abbreviated, time: .shortened))" } ?? "Nothing queued",
                symbol: "clock.fill",
                tint: Theme.warning
            ) { model.detail = .scheduled }
        }
    }

    private var actionCount: Int { model.actionableUnread.count + model.waitingReplies.count }

    // MARK: - Smart Labels Strip

    private var smartLabelsStrip: some View {
        HStack(spacing: 12) {
            ForEach(SmartLabel.allCases) { label in
                HomeSmartLabelTile(
                    label: label,
                    total: model.smartLabelCount(label, in: model.filter),
                    unread: model.smartLabelUnreadCount(label, in: model.filter),
                    loading: !model.labelSnapshotReady,
                    partial: scopedAccounts.contains { model.backfilling.contains($0.id) || model.backfillErrors[$0.id] != nil }
                ) {
                    model.showSmartLabel(label)
                }
            }
        }
    }

    // MARK: - Needs You Today (Daily Brief & Commitments)

    @ViewBuilder
    private var needsYouTodayCard: some View {
        let _ = commitmentsRevision
        let commitments = ProactiveInboxEngine.shared.pendingCommitments()
        if dailyBrief != nil || !commitments.isEmpty || briefLoading {
            homeCard("Needs you today", subtitle: dailyBrief.map { "Daily brief · \($0.generatedAt.formatted(date: .omitted, time: .shortened))" } ?? "Commitments & daily brief", actionTitle: briefLoading ? "Updating…" : "Refresh brief") {
                guard !briefLoading else { return }
                briefLoading = true
                Task {
                    let generated = await ProactiveInboxEngine.shared.generateDailyBrief(needsReply: priorityUnread, waiting: followUps, engine: model.aiEngine)
                    await MainActor.run {
                        if let generated { dailyBrief = generated }
                        briefLoading = false
                    }
                }
            } content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let brief = dailyBrief {
                        Text(brief.summary)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.primary.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !commitments.isEmpty {
                        if dailyBrief != nil { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        sectionLabel("Commitments from your sent mail")
                        ForEach(commitments.prefix(3)) { item in
                            HStack(spacing: 10) {
                                Image(systemName: "clock.badge.checkmark")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.subject.isEmpty ? "(No subject)" : item.subject)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Text("“\(item.phrase)” · Due \(item.suggestedDueDate.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Button("Remind me") {
                                    ProactiveInboxEngine.shared.confirmCommitment(id: item.id)
                                    commitmentsRevision &+= 1
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button {
                                    ProactiveInboxEngine.shared.dismissCommitment(id: item.id)
                                    commitmentsRevision &+= 1
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Theme.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Main Action Queue

    private var priorityCard: some View {
        homeCard("Needs your attention", subtitle: prioritySubtitle) {
            if !model.homeSnapshotReady || !model.attentionSnapshotReady {
                ProgressView("Checking your inbox…").controlSize(.small).padding(12)
            } else if priorityUnread.isEmpty && followUps.isEmpty {
                calmInbox
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if !priorityUnread.isEmpty {
                        sectionLabel("Important unread")
                        priorityList(priorityUnread, badge: nil, badgeTint: Theme.accent)
                    }
                    if !priorityUnread.isEmpty && !followUps.isEmpty {
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 6)
                    }
                    if !followUps.isEmpty {
                        sectionLabel("Waiting for reply")
                        priorityList(followUps, badge: "Follow up", badgeTint: Theme.warning)
                    }
                    if showAllAttention || actionCount > priorityUnread.count + followUps.count {
                        Button(showAllAttention ? "Show fewer" : "Show all \(actionCount) items") { showAllAttention.toggle() }
                            .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    }
                }
            }
        }
    }

    private var prioritySubtitle: String {
        guard model.homeSnapshotReady && model.attentionSnapshotReady else { return AppLanguage.text("Checking your inbox…") }
        let total = actionCount
        return total == 0 ? AppLanguage.text("No recent priority items found") : AppLanguage.format("%lld items to review", total)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(AppLanguage.text(title).uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(Theme.secondary.opacity(0.85))
            .padding(.horizontal, 6)
            .padding(.top, 2)
    }

    private func priorityList(_ messages: [MailMessage], badge: String?, badgeTint: Color) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                mailRow(message, badge: badge, badgeTint: badgeTint)
                if index < messages.count - 1 {
                    Rectangle().fill(Theme.hairline.opacity(0.75)).frame(height: 1).padding(.leading, 54)
                }
            }
        }
    }

    private var calmInbox: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(successTint.opacity(0.12)).frame(width: 40, height: 40)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(successTint)
            }
            VStack(alignment: .leading, spacing: 2.5) {
                Text("No recent priority items")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Other unread mail may still be in your Inbox.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }

    private func mailRow(_ message: MailMessage, badge: String?, badgeTint: Color) -> some View {
        Button { model.open(message) } label: {
            HStack(spacing: 12) {
                MailAvatar(name: message.sender, email: message.fromAddr, size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        if !message.isRead && badge == nil {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6)
                        }
                        Text(message.subject.isEmpty ? "(no subject)" : message.subject)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        if let badge {
                            Text(badge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(badgeTint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(badgeTint.opacity(0.12), in: Capsule())
                                .fixedSize()
                        }
                    }
                    Text(message.sender.isEmpty ? message.fromAddr : message.sender)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 10)
                if let date = message.date {
                    Text(shortDate(date))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary.opacity(0.9))
                        .lineLimit(1)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.secondary.opacity(0.45))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomeRowButtonStyle())
        .accessibilityLabel(AppLanguage.format("Open %@", message.subject.isEmpty ? AppLanguage.text("Untitled email") : message.subject))
    }

    // MARK: - Right Rail

    private var sidebarStack: some View { railStack(includeAI: true) }

    private func railStack(includeAI: Bool) -> some View {
        VStack(spacing: 18) {
            if includeAI { ackAICard }
            scheduledCard
            accountHealthCard
            if !model.draft.to.isEmpty || !model.draft.subject.isEmpty || !model.draft.attachments.isEmpty { draftCard }
            if !failedScheduled.isEmpty { deliveryReviewCard }
            if !scopedErrors.isEmpty { syncIssueCard }
        }
    }

    private var recentMailCard: some View {
        homeCard("Recent inbox", subtitle: "Latest mail across your selected accounts", actionTitle: "Open inbox") { model.show(.inbox) } content: {
            if model.homeRecentInbox.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: model.loading ? "arrow.triangle.2.circlepath" : "tray")
                        .foregroundStyle(Theme.secondary)
                    Text(model.loading ? "Fetching your inbox…" : "No inbox mail indexed yet")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.vertical, 14)
                if model.accounts.isEmpty {
                    Button("Connect an account") { model.detail = .addAccount }
                        .buttonStyle(HomeActionButtonStyle())
                }
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(model.homeRecentInbox.enumerated()), id: \.element.id) { index, message in
                        mailRow(message, badge: message.isRead ? nil : "Unread", badgeTint: Theme.accent)
                        if index + 1 < model.homeRecentInbox.count {
                            Rectangle().fill(Theme.hairline.opacity(0.75)).frame(height: 1).padding(.leading, 54)
                        }
                    }
                }
            }
        }
    }

    private var accountHealthCard: some View {
        homeCard("Accounts & sync", actionTitle: "Manage") { model.detail = .settings } content: {
            VStack(spacing: 10) {
                ForEach(model.accounts.filter { model.filter == nil || $0.id == model.filter }) { account in
                    let unread = model.unread(in: account.id)
                    let hasError = model.errors[account.id] != nil
                    HStack(alignment: .center, spacing: 11) {
                        ProviderMark(preset: account.preset, size: 22)
                            .frame(width: 34, height: 34)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(account.email)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                            Text(model.errors[account.id] ?? model.backfillErrors[account.id] ?? model.syncProgress[account.id] ?? "\(model.loadedCount(for: account.id).formatted()) indexed")
                                .font(.system(size: 10.5))
                                .foregroundStyle(hasError ? Theme.warning : Theme.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if model.backfilling.contains(account.id) {
                            ProgressView().controlSize(.mini)
                        } else if unread > 0 {
                            Text(unread.formatted())
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .monospacedDigit()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.accent.opacity(0.11), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Theme.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private var draftCard: some View {
        homeCard("Continue writing") {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.draft.subject.isEmpty ? "Unfinished draft" : model.draft.subject)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                if !model.draft.to.isEmpty {
                    Text(model.draft.to)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Button("Resume draft") { model.compose() }
                    .buttonStyle(HomeActionButtonStyle())
            }
        }
    }

    private var failedScheduled: [ScheduledMail] {
        model.scheduled.filter { $0.lastTried != nil && $0.id != model.sendingItemID && (model.filter == nil || $0.accountID == model.filter) }
    }

    private var deliveryReviewCard: some View {
        homeCard("Delivery needs review") {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(failedScheduled.count) queued message(s) need review", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.warning)
                Text("Check Sent before retrying an uncertain delivery.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                Button("Review scheduled mail") { model.detail = .scheduled }
                    .buttonStyle(HomeActionButtonStyle())
            }
        }
    }

    private var scheduledCard: some View {
        homeCard("Next scheduled sends", actionTitle: "View all") { model.detail = .scheduled } content: {
            if upcomingScheduled.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.secondary.opacity(0.8))
                        .frame(width: 28, height: 28)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Nothing scheduled")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.82))
                        Text("Schedule sends from Compose or Reply")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
            } else {
                VStack(spacing: 8) {
                    ForEach(upcomingScheduled.prefix(3)) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.subject.isEmpty ? "(no subject)" : item.subject)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Image(systemName: item.lastError == nil ? "clock" : "exclamationmark.triangle")
                                Text(item.lastError == nil ? item.sendAt.formatted(date: .abbreviated, time: .shortened) : "Needs attention")
                                Spacer()
                                Text(item.to).lineLimit(1)
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(item.lastError == nil ? Theme.secondary : Theme.warning)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Theme.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - AckAI Hero Card

    private var ackAICard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                AckMascot(size: 26, mood: mascotMood)
                    .padding(4)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text("AckAI")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(aiAvailable ? Color(red: 0.20, green: 0.76, blue: 0.42) : Theme.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(aiAvailable ? "Ready" : "Not set up")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("What should we handle today?")
                    .font(.system(size: 16.5, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Ask about your mail, or start with a suggestion.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }

            HStack(spacing: 8) {
                Image(systemName: "sparkle")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                TextField("Ask AckAI…", text: $askText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.primary)
                    .focused($askFocused)
                    .onSubmit(sendAsk)
                Button(action: sendAsk) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(canAsk ? Theme.actionText : Theme.secondary)
                        .frame(width: 24, height: 24)
                        .background(canAsk ? Theme.actionFill : Theme.hairline, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canAsk)
                .accessibilityLabel("Send to AckAI")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(askFocused ? Theme.accent.opacity(0.65) : Theme.hairline, lineWidth: 1)
            )
            .opacity(aiAvailable ? 1 : 0.65)
            .disabled(!aiAvailable)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                aiQuickPromptChip("Plan my day", symbol: "sparkles") { startDailyPlan() }
                aiQuickPromptChip("Summarize unread", symbol: "text.alignleft") {
                    runQuickPrompt("Summarize my most important unread emails from the last 48 hours with clear bullets and sender names.")
                }
                aiQuickPromptChip("Find deadlines", symbol: "calendar.badge.clock") {
                    runQuickPrompt("Check my recent emails for upcoming deadlines, bills due, meetings, or response dates and list them chronologically.")
                }
                aiQuickPromptChip("Needs a reply", symbol: "arrowshape.turn.up.left") {
                    runQuickPrompt("Which recent emails are waiting for my reply? List them by urgency with sender and a one-line reason.")
                }
            }
            .disabled(!aiAvailable || model.chat.busy)
            .opacity(aiAvailable ? 1 : 0.6)

            if !aiAvailable {
                Button { model.detail = .settings } label: {
                    HStack(spacing: 4) {
                        Text("Set up an AI engine in Settings")
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private var canAsk: Bool {
        aiAvailable && !model.chat.busy && !askText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendAsk() {
        let text = askText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAsk else { return }
        askText = ""
        runQuickPrompt(text)
    }

    private func aiQuickPromptChip(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        HomeQuickPromptChip(title: title, symbol: symbol, action: action)
    }

    private func startDailyPlan() {
        runQuickPrompt("Review my mail for today and give me a short action plan. Identify only: decisions I need to make, deadlines with dates, emails that need a reply, and scheduled sends or follow-ups that need attention. Read the relevant emails before answering, cite each item with its source, and say when there is nothing actionable. Do not send or schedule anything.")
    }

    private func runQuickPrompt(_ prompt: String) {
        model.activeSmartLabel = nil
        model.detail = .chat
        model.chat.send(prompt)
    }

    private var syncIssueCard: some View {
        homeCard("Sync needs attention") {
            VStack(alignment: .leading, spacing: 8) {
                Text(scopedErrors.first ?? "One or more accounts need to reconnect.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.warning)
                    .lineLimit(3)
                Button("Review accounts") { model.detail = .settings }
                    .buttonStyle(HomeActionButtonStyle())
            }
        }
    }

    // MARK: - Elevated Card Container

    private func homeCard<C: View>(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder content: () -> C
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    if let subtitle {
                        Text(AppLanguage.text(subtitle))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                if let actionTitle, let action {
                    Button(action: action) {
                        HStack(spacing: 3) {
                            Text(LocalizedStringKey(actionTitle))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

// MARK: - Sculptural Metric & Smart Label Tiles

private struct HomeMetricTile: View {
    let value: String
    let label: String
    let caption: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 32, height: 32)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(hovered ? tint : Theme.secondary.opacity(0.35))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(value)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.primary)
                    Text(LocalizedStringKey(label))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.85))
                        .lineLimit(1)
                    Text(caption)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(hovered ? tint.opacity(0.35) : Theme.hairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered)
        .accessibilityLabel("\(value) \(AppLanguage.text(label))")
    }
}

private struct HomeSmartLabelTile: View {
    let label: SmartLabel
    let total: Int
    let unread: Int
    let loading: Bool
    let partial: Bool
    let action: () -> Void
    @State private var hovered = false

    private var color: Color { Theme.color(label.colorHex) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                SmartTagIcon(color: color, size: 15)
                    .frame(width: 34, height: 34)
                    .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(label.title))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text(loading ? "Indexing…" : (partial ? "\(total.formatted()) indexed" : "\(total.formatted()) mail"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if unread > 0 {
                    Text(unread.formatted())
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(color)
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(color.opacity(0.12), in: Capsule())
                        .fixedSize()
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(hovered ? color.opacity(0.45) : Theme.hairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered)
    }
}

// MARK: - Button Styles

private struct HomeActionButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HomeButtonBody(configuration: configuration, prominent: prominent, isEnabled: isEnabled)
    }
}

private struct HomeRowButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                (configuration.isPressed ? Theme.selected : (hovered ? Theme.selected.opacity(0.55) : .clear)),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.13), value: hovered)
    }
}

private struct HomeQuickPromptChip: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(hovered ? Theme.accent : Theme.secondary)
                Text(LocalizedStringKey(title))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(hovered ? Theme.selected : Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(hovered ? Theme.accent.opacity(0.35) : Theme.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if reduceMotion { hovered = inside }
            else { withAnimation(.easeOut(duration: 0.12)) { hovered = inside } }
        }
    }
}

private struct HomeButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    let isEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(prominent ? Theme.accentForeground : Color.primary)
            .padding(.horizontal, 15)
            .padding(.vertical, 8.5)
            .background {
                if prominent {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Theme.accent, Theme.accent.opacity(0.88)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .opacity(configuration.isPressed ? 0.80 : (hovered ? 0.94 : 1))
                } else {
                    Capsule()
                        .fill(Theme.canvas)
                        .opacity(configuration.isPressed ? 0.78 : 1)
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(prominent ? Theme.accentForeground.opacity(0.18) : (hovered ? Theme.accent.opacity(0.35) : Theme.hairline), lineWidth: 1)
            }
            .shadow(color: prominent ? Theme.accent.opacity(hovered ? 0.34 : 0.22) : Color.black.opacity(0.04),
                    radius: prominent ? (hovered ? 12 : 8) : 4, y: prominent ? 4 : 2)
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
    }
}
