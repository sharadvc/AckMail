import SwiftUI

struct SnoozedView: View {
    @ObservedObject var model: AppModel
    private var entries: [(key: String, value: SnoozedMail)] { model.snoozed.sorted { $0.value.until < $1.value.until } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Snoozed")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .tracking(-0.3)
                    if !entries.isEmpty {
                        Text("\(entries.count)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                Text("Hidden locally until the selected time. Server unread counts stay unchanged.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 16)

            Rectangle().fill(Theme.hairline).frame(height: 1)

            if let error = model.snoozedStoreError {
                ContentUnavailableView("Snoozes unavailable", systemImage: "exclamationmark.triangle", description: Text(error))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                ContentUnavailableView {
                    Label("Nothing snoozed", systemImage: "moon.zzz")
                } description: {
                    Text("Snooze any email from the reader toolbar or right-click menu.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(entries, id: \.key) { entry in
                            HStack(spacing: 12) {
                                MailAvatar(name: entry.value.message.sender, email: entry.value.message.fromAddr, size: 34)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.value.message.subject.isEmpty ? "(No subject)" : entry.value.message.subject)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)
                                    Text("\(entry.value.message.sender) · Until \(entry.value.until.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.system(size: 11.5).monospacedDigit())
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Button("Wake now") { model.wake(entry.key) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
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
}
