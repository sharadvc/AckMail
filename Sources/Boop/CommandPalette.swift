import SwiftUI

struct CommandPalette: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var keyboardScrollToken = 0
    @State private var hoveredID: String?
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
            Command(title: "Compose", symbol: "square.and.pencil") { model.composeNew() },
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
        let items = filteredCommands
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                TextField("Type a command or search…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
                    .onSubmit { runSelected(items) }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
                }
                Text("ESC")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.hairline))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Rectangle().fill(Theme.hairline).frame(height: 1)

            if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.secondary.opacity(0.6))
                    Text("No matching commands")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, command in
                                let isSelected = index == selectedIndex
                                let isHovered = hoveredID == command.id
                                Button {
                                    model.commandPaletteOpen = false
                                    command.action()
                                } label: {
                                    HStack(spacing: 11) {
                                        Image(systemName: command.symbol)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(isSelected ? Theme.accentForeground : Theme.accent)
                                            .frame(width: 28, height: 28)
                                            .background(
                                                isSelected ? Theme.accent : Theme.accent.opacity(0.11),
                                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            )
                                        Text(command.title)
                                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(Color.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if isSelected {
                                            Text("↵")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(Theme.secondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(isSelected ? Theme.selected : (isHovered ? Theme.selected.opacity(0.55) : Color.clear))
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .id(command.id)
                                .onHover { inside in
                                    if inside {
                                        hoveredID = command.id
                                    } else if hoveredID == command.id {
                                        hoveredID = nil
                                    }
                                }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: keyboardScrollToken) { _, _ in
                        if items.indices.contains(selectedIndex) {
                            proxy.scrollTo(items[selectedIndex].id, anchor: .center)
                        }
                    }
                }
            }

            Rectangle().fill(Theme.hairline).frame(height: 1)

            HStack(spacing: 14) {
                Label("Navigate", systemImage: "arrow.up.arrow.down")
                Label("Run", systemImage: "return")
                Spacer()
                Text("\(items.count) command\(items.count == 1 ? "" : "s")")
                    .monospacedDigit()
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.sidebar.opacity(0.6))
        }
        .frame(width: 520, height: 420)
        .background(Theme.canvas)
        .onAppear {
            selectedIndex = 0
            searchFocused = true
        }
        .onChange(of: query) { _, _ in selectedIndex = 0 }
        .onKeyPress(.upArrow) {
            guard !items.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex - 1 + items.count) % items.count
            keyboardScrollToken &+= 1
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !items.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex + 1) % items.count
            keyboardScrollToken &+= 1
            return .handled
        }
        .onKeyPress(.escape) {
            model.commandPaletteOpen = false
            return .handled
        }
    }

    private func runSelected(_ items: [Command]) {
        guard !items.isEmpty else { return }
        let idx = min(max(0, selectedIndex), items.count - 1)
        model.commandPaletteOpen = false
        items[idx].action()
    }
}
