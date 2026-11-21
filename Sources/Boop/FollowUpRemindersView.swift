import SwiftUI

struct FollowUpRemindersView: View {
    @ObservedObject var model: AppModel
    private var reminders: [FollowUpReminder] {
        model.followUpReminders.filter { model.filter == nil || $0.message.accountID == model.filter }
            .sorted { $0.due < $1.due }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Follow-up reminders").font(.system(size: 22, weight: .semibold))
            Text("AckMail checks accessible mail folders for replies when a reminder is due. Checks run while AckMail is open.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            if reminders.isEmpty {
                ContentUnavailableView("No follow-up reminders", systemImage: "bell.badge",
                                       description: Text("Open a sent message and choose a reminder from its toolbar."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(reminders) { reminder in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: reminder.state == .ready ? "bell.badge.fill" : "bell")
                                    .foregroundStyle(reminder.state == .ready ? Theme.accent : Theme.secondary)
                                    .frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(reminder.message.subject).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    Text("Due \(reminder.due.formatted(date: .abbreviated, time: .shortened)) · \(status(reminder))")
                                        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                    if let error = reminder.error { Text(error).font(.system(size: 10)).foregroundStyle(Theme.warning).lineLimit(3) }
                                }
                                Spacer()
                                Button("Open") { model.open(reminder.message) }.buttonStyle(.bordered)
                                if reminder.state == .ready {
                                    Button("Draft follow-up") { model.composeFollowUp(reminder.message) }.buttonStyle(.bordered)
                                }
                                Button("Remove") { model.removeFollowUpReminder(reminder.id) }.buttonStyle(.bordered)
                            }
                            .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
