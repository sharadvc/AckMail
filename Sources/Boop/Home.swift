import SwiftUI

/// The mail cockpit: a concise starting point for deciding what to do next.
struct HomeView: View {
    @ObservedObject var model: AppModel
    private let successTint = Color(red: 0.25, green: 0.70, blue: 0.48)

    private var upcomingScheduled: [ScheduledMail] { model.scheduled.sorted { $0.sendAt < $1.sendAt } }
    private var priorityUnread: [MailMessage] { Array(model.latestUnread.prefix(4)) }
    private var followUps: [MailMessage] { Array(model.waitingReplies.prefix(3)) }
    private var mascotMood: MascotMood {
        if model.chat.busy { return .warm }
        let latestReply = model.chat.lines.last(where: { $0.role == .assistant })?.text ?? ""
        return MascotMood.forResponse(latestReply)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                focusSummary
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        priorityCard.frame(maxWidth: .infinity, alignment: .top)
                        sidebarStack.frame(width: 310, alignment: .top)
                    }
                    .frame(minWidth: 780)
                    VStack(spacing: 18) {
                        priorityCard
                        sidebarStack
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 1060, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(greeting).font(.system(size: 28, weight: .bold, design: .rounded))
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 16)
            syncStatus
            Button { model.compose() } label: {
                Label("Compose", systemImage: "square.and.pencil").font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(HomeActionButtonStyle(prominent: true))
            .help("Compose a new email")
        }
    }

    private var syncStatus: some View {
        HStack(spacing: 7) {
            Image(systemName: model.loading ? "arrow.triangle.2.circlepath" : (model.errors.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.errors.isEmpty ? successTint : Theme.warning)
            Text(syncLabel).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline))
        .accessibilityLabel(syncLabel)
    }

    private var syncLabel: String {
        if !model.errors.isEmpty { return "Sync needs attention" }
        if model.loading { return "Syncing mail" }
        return model.updated.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Not synced yet"
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    // MARK: - Decision layer

    private var focusSummary: some View {
        HStack(spacing: 12) {
            focusButton(value: actionCount.formatted(), label: "need your attention", symbol: "checklist", tint: Theme.accent) { model.show(.inbox) }
            Divider().frame(height: 38)
            focusButton(value: model.receivedTodayCount.formatted(), label: "received today", symbol: "tray.and.arrow.down", tint: successTint) { model.show(.inbox) }
            Divider().frame(height: 38)
            focusButton(value: upcomingScheduled.count.formatted(), label: upcomingScheduled.isEmpty ? "scheduled sends" : "scheduled to send", symbol: "clock.arrow.circlepath", tint: Theme.warning) { model.detail = .scheduled }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
    }

    private var actionCount: Int { priorityUnread.count + followUps.count }

    private func focusButton(value: String, label: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(value).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(label).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(HomeMetricButtonStyle())
        .accessibilityLabel("\(value) \(label)")
    }

    // MARK: - Main action queue

    private var priorityCard: some View {
        homeCard("Needs your attention", subtitle: prioritySubtitle) {
            if priorityUnread.isEmpty && followUps.isEmpty {
                calmInbox
            } else {
                if !priorityUnread.isEmpty {
                    sectionLabel("Unread")
                    priorityList(priorityUnread, badge: nil)
                }
                if !priorityUnread.isEmpty && !followUps.isEmpty { Divider().padding(.vertical, 4) }
                if !followUps.isEmpty {
                    sectionLabel("Waiting for reply")
                    priorityList(followUps, badge: "Follow up")
                }
            }
        }
    }

    private var prioritySubtitle: String {
        let total = actionCount
        return total == 0 ? "Nothing needs a response right now" : "\(total) item\(total == 1 ? "" : "s") to review"
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Theme.secondary)
    }

    private func priorityList(_ messages: [MailMessage], badge: String?) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                mailRow(message, badge: badge)
                if index < messages.count - 1 { Divider().padding(.leading, 52) }
            }
        }
    }

    private var calmInbox: some View {
        HStack(spacing: 11) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 24)).foregroundStyle(successTint)
            VStack(alignment: .leading, spacing: 2) {
                Text("You’re caught up").font(.system(size: 13, weight: .semibold))
                Text("No unread messages or follow-ups need attention.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.vertical, 10)
    }

    private func mailRow(_ message: MailMessage, badge: String?) -> some View {
        Button { model.open(message) } label: {
            HStack(spacing: 11) {
                MailAvatar(name: message.sender, email: message.fromAddr, size: 32)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(message.subject.isEmpty ? "(no subject)" : message.subject).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if let badge {
                            Text(badge).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.warning)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.warning.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(message.sender).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let date = message.date {
                    Text(date.formatted(.dateTime.month(.abbreviated).day().hour().minute())).font(.system(size: 10.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary.opacity(0.7))
            }
            .padding(.horizontal, 2).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(HomeRowButtonStyle())
        .accessibilityLabel("Open \(message.subject.isEmpty ? "untitled email" : message.subject)")
    }

    // MARK: - Right rail

    private var sidebarStack: some View {
        VStack(spacing: 18) {
            if !upcomingScheduled.isEmpty { scheduledCard }
            ackAICard
            if !model.errors.isEmpty { syncIssueCard }
        }
    }

    private var scheduledCard: some View {
        homeCard("Next scheduled sends", actionTitle: "View all") { model.detail = .scheduled } content: {
            if upcomingScheduled.isEmpty {
                HStack(spacing: 9) {
                    Image(systemName: "clock").foregroundStyle(Theme.secondary)
                    Text("Nothing is scheduled to send.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }.padding(.vertical, 5)
            } else {
                ForEach(upcomingScheduled.prefix(3)) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.subject.isEmpty ? "(no subject)" : item.subject).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        HStack(spacing: 5) {
                            Image(systemName: item.lastError == nil ? "clock" : "exclamationmark.triangle")
                            Text(item.lastError == nil ? item.sendAt.formatted(date: .abbreviated, time: .shortened) : "Needs attention")
                            Spacer()
                            Text(item.to).lineLimit(1)
                        }
                        .font(.system(size: 10.5)).foregroundStyle(item.lastError == nil ? Theme.secondary : Theme.warning)
                    }.padding(.vertical, 5)
                }
            }
        }
    }

    private var ackAICard: some View {
        homeCard("AckAI") {
            HStack(alignment: .top, spacing: 11) {
                AckMascot(thinking: model.chat.busy, size: 38, mood: mascotMood, animateEyes: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Start with a mail plan").font(.system(size: 13, weight: .semibold))
                    Text("AckAI spots decisions, deadlines, and current replies worth your time.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button { startDailyPlan() } label: {
                Label("Plan my mail today", systemImage: "sparkles").font(.system(size: 12.5, weight: .semibold)).frame(maxWidth: .infinity)
            }
            .buttonStyle(HomeActionButtonStyle(prominent: true))
            .disabled(!Assistant.canRun(model.aiEngine) || model.chat.busy)
            .help("Ask AckAI to create a focused plan from your mail")
            if !Assistant.canRun(model.aiEngine) {
                Text("Set up an AI engine in Settings to use AckAI.").font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func startDailyPlan() {
        model.detail = .chat
        model.chat.send("Review my mail for today and give me a short action plan. Identify only: decisions I need to make, deadlines with dates, emails that need a reply, and scheduled sends or follow-ups that need attention. Read the relevant emails before answering, cite each item with its source, and say when there is nothing actionable. Do not send or schedule anything.")
    }

    private var syncIssueCard: some View {
        homeCard("Sync needs attention") {
            VStack(alignment: .leading, spacing: 7) {
                Text(model.errors.values.first ?? "One or more accounts need to reconnect.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.warning).lineLimit(3)
                Button("Review accounts") { model.detail = .settings }.buttonStyle(HomeActionButtonStyle())
            }
        }
    }

    private func homeCard<C: View>(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder content: () -> C
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    if let subtitle { Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
                }
                Spacer()
                if let actionTitle, let action {
                    Button(actionTitle, action: action).font(.system(size: 11.5, weight: .medium)).buttonStyle(.plain).foregroundStyle(Theme.accent)
                }
            }
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
    }
}

private struct HomeActionButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HomeButtonBody(configuration: configuration, prominent: prominent, isEnabled: isEnabled)
    }
}

private struct HomeMetricButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(configuration.isPressed ? Theme.selected.opacity(0.9) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct HomeRowButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .background((configuration.isPressed ? Theme.selected.opacity(0.82) : (hovered ? Theme.selected.opacity(0.55) : .clear)), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.13), value: hovered)
    }
}

private struct HomeButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    let isEnabled: Bool
    @State private var hovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(prominent ? Theme.actionText : Color.primary)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(prominent ? Theme.actionFill : Theme.canvas)
                    .opacity(configuration.isPressed ? 0.72 : (hovered ? 0.85 : 1))
            }
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(prominent ? Color.clear : Theme.hairline) }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.14), value: hovered)
    }
}
