import SwiftUI

struct SnoozedView: View {
    @ObservedObject var model: AppModel
    private var entries: [(key: String, value: SnoozedMail)] { model.snoozed.sorted { $0.value.until < $1.value.until } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Snoozed").font(.system(size: 22, weight: .semibold))
            Text("Hidden on this Mac until the selected time. The server's unread count is unchanged.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            if entries.isEmpty {
                ContentUnavailableView("Nothing snoozed", systemImage: "moon.zzz").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(entries, id: \.key) { entry in
                            HStack(spacing: 10) {
                                MailAvatar(name: entry.value.message.sender, email: entry.value.message.fromAddr, size: 32)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.value.message.subject.isEmpty ? "(No subject)" : entry.value.message.subject)
                                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    Text("\(entry.value.message.sender) · \(entry.value.until.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Button("Wake now") { model.wake(entry.key) }.buttonStyle(.bordered)
                            }
                            .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
                        }
                    }
                }
            }
        }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
