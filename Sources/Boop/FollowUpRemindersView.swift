import SwiftUI

struct FollowUpRemindersView: View {
    @ObservedObject var model: AppModel
    private var reminders: [FollowUpReminder] {
        model.followUpReminders.filter { model.filter == nil || $0.message.accountID == model.filter }
            .sorted { $0.due < $1.due }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Follow-up reminders")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .tracking(-0.3)
                    if !reminders.isEmpty {
                        Text("\(reminders.count)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                Text("AckMail checks for replies automatically while open and surfaces threads that need a nudge.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 16)

            Rectangle().fill(Theme.hairline).frame(height: 1)

            if let error = model.followUpStoreError {
                ContentUnavailableView("Reminders unavailable", systemImage: "exclamationmark.triangle", description: Text(error))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if reminders.isEmpty {
                ContentUnavailableView("No follow-up reminders", systemImage: "bell.badge",
                                       description: Text("Open a sent message and choose a reminder from its toolbar."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(reminders) { reminder in
                            HStack(alignment: .center, spacing: 12) {
                                Image(systemName: reminder.state == .ready ? "bell.badge.fill" : "bell")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(reminder.state == .ready ? Theme.accent : Theme.secondary)
                                    .frame(width: 34, height: 34)
                                    .background((reminder.state == .ready ? Theme.accent : Theme.secondary).opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(reminder.message.subject.isEmpty ? "(No subject)" : reminder.message.subject)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)
                                    Text("Due \(reminder.due.formatted(date: .abbreviated, time: .shortened)) · \(status(reminder))")
                                        .font(.system(size: 11.5).monospacedDigit())
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                    if let error = reminder.error {
                                        Text(error).font(.system(size: 11)).foregroundStyle(Theme.warning).lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 8)
                                if reminder.state == .ready {
                                    Button("Draft follow-up") { model.composeFollowUp(reminder.message) }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                }
                                Button("Open") { model.open(reminder.message) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button(role: .destructive) { model.removeFollowUpReminder(reminder.id) } label: {
                                    Image(systemName: "xmark.circle")
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(ReaderToolButtonStyle())
                                .help("Remove reminder")
                                .accessibilityLabel("Remove follow-up reminder")
                            }
                            .padding(14)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                        }
                    }
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.canvas)
    }

    private func status(_ reminder: FollowUpReminder) -> String {
        switch reminder.state {
        case .waiting: return reminder.due <= Date() ? "Checking for replies…" : "Waiting"
        case .ready: return "No newer reply found in checked folders"
        case .replied: return "Reply found"
        case .checkFailed: return "Couldn’t verify replies · will retry"
        }
    }
}
