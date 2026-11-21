import SwiftUI

struct CommandPalette: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private struct Command: Identifiable {
        let title: String
        let symbol: String
        let action: () -> Void
        var id: String { title }
    }

    private var commands: [Command] {
        let mailActions: [Command]
        if case .message(let id) = model.detail, let message = model.message(id) {
            mailActions = [
                Command(title: "Reply to message", symbol: "arrowshape.turn.up.left") { model.compose(reply: message) },
                Command(title: "Forward message", symbol: "arrowshape.turn.up.right") { model.compose(forward: message) },
                Command(title: "Archive message", symbol: "archivebox") { model.move(message, to: .archive) },
                Command(title: "Move message to Trash", symbol: "trash") { model.move(message, to: .trash) },
                Command(title: message.isRead ? "Mark message unread" : "Mark message read", symbol: "envelope") { model.toggleRead(message) },
                Command(title: "Snooze message for one hour", symbol: "moon.zzz") { model.snooze(message, until: Date().addingTimeInterval(3600)) },
                Command(title: "Snooze message until tomorrow", symbol: "clock") { model.snooze(message, until: Date().addingTimeInterval(86400)) }
            ]
        } else { mailActions = [] }
        return mailActions + [
            Command(title: "Home", symbol: "house") { model.detail = .home },
            Command(title: "Inbox", symbol: "tray") { model.show(.inbox) },
            Command(title: "Drafts", symbol: "doc") { model.show(.drafts) },
            Command(title: "Sent", symbol: "paperplane") { model.show(.sent) },
            Command(title: "Archive", symbol: "archivebox") { model.show(.archive) },
            Command(title: "Compose", symbol: "square.and.pencil") { model.compose() },
            Command(title: "AckAI", symbol: "sparkles") { model.detail = .chat },
            Command(title: "AckAI: Plan my mail today", symbol: "wand.and.stars") {
                model.activeSmartLabel = nil
                model.detail = .chat
                model.chat.send("Review my mail for today and give me a short action plan with deadlines and needed replies.")
            },
            Command(title: "AckAI: Summarize unread (48h)", symbol: "text.alignleft") {
                model.activeSmartLabel = nil
                model.detail = .chat
                model.chat.send("Summarize my most important unread emails from the last 48 hours.")
            },
            Command(title: "AckAI: Find deadlines & bills", symbol: "calendar.badge.clock") {
                model.activeSmartLabel = nil
                model.detail = .chat
                model.chat.send("Check my recent emails for upcoming deadlines, bills due, meetings, or response dates.")
            },
            Command(title: "To-do", symbol: "checklist") { model.detail = .followUpReminders },
            Command(title: "Calendar", symbol: "calendar") { model.detail = .calendar },
            Command(title: "Subscriptions", symbol: "envelope.badge") { model.detail = .subscriptions },
            Command(title: "Snoozed", symbol: "moon.zzz") { model.detail = .snoozed },
            Command(title: "Scheduled", symbol: "clock") { model.detail = .scheduled },
            Command(title: "Settings", symbol: "gearshape") { model.detail = .settings },
            Command(title: "Junk", symbol: "exclamationmark.octagon") { model.show(.junk) },
            Command(title: "Trash", symbol: "trash") { model.show(.trash) },
            Command(title: "Waiting for Reply", symbol: "clock.arrow.circlepath") { model.detail = .waitingReplies },
            Command(title: "Important", symbol: "star") { model.detail = .important },
            Command(title: "Refresh mail", symbol: "arrow.clockwise") { Task { await model.refresh() } }
        ] + SmartLabel.allCases.map { label in
            Command(title: "Smart Label: \(label.title)", symbol: "tag") {
                model.showSmartLabel(label)
            }
        } + model.accounts.map { account in
            Command(title: "Switch to \(account.email)", symbol: "person.crop.circle") {
                model.filter = account.id
                model.show(.inbox)
            }
        }
    }

    private var filteredCommands: [Command] {
        commands.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search commands", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($searchFocused)
                .padding(18)
            Divider()
            if filteredCommands.isEmpty {
                Text("No matching commands").foregroundStyle(.secondary).padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredCommands) { command in
                            Button {
                                model.commandPaletteOpen = false
                                command.action()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: command.symbol)
                                        .foregroundStyle(Theme.accent)
                                        .frame(width: 30, height: 30)
                                        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    Text(command.title).font(.system(size: 13, weight: .medium))
                                    Spacer()
                                    Image(systemName: "arrow.up.left").font(.system(size: 10)).foregroundStyle(Theme.secondary)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SidebarRowStyle(selected: false))
                        }
                    }.padding(8)
                }
            }
        }
        .frame(width: 440, height: 390)
        .background(Theme.canvas)
        .onAppear { searchFocused = true }
        .onSubmit {
            if let first = filteredCommands.first {
                model.commandPaletteOpen = false
                first.action()
            }
        }
    }
}
