import SwiftUI

/// Mail queued to send later. Boop's timer sends each item once it is due.
struct ScheduledView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Scheduled").font(.system(size: 22, weight: .semibold))
                Text("\(model.scheduled.count) queued · AckMail must be running to send")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 12)
            Divider()
            if model.scheduled.isEmpty {
                ContentUnavailableView {
                    Label("Nothing scheduled", systemImage: "clock")
                } description: {
                    Text("Use Schedule in the composer to send later.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.scheduled) { item in
                            row(item)
                            Divider()
                        }
                    }
                    .padding(.horizontal, 22)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ s: ScheduledMail) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.subject.isEmpty ? "(no subject)" : s.subject)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text("To \(s.to)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Label(s.sendAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                if let e = s.lastError {
                    Text("Send did not complete: \(e). Check Sent before trying again.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.warning)
                        .lineLimit(2)
                } else if s.lastTried != nil {
                    Text("Delivery may be uncertain. Check Sent before trying again.")
                        .font(.system(size: 11)).foregroundStyle(Theme.warning).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            if model.sendingItemID == s.id {
                ProgressView().controlSize(.small)
                Text("Sending…").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            Button("Edit") { model.restoreScheduled(s) }
                .buttonStyle(.bordered)
                .disabled(model.sendingItemID == s.id)
            Button(role: .destructive) { model.cancelScheduled(s) } label: {
                Image(systemName: "xmark.circle").frame(width: 30, height: 30)
            }
            .buttonStyle(ReaderToolButtonStyle())
            .disabled(model.sendingItemID == s.id)
            .help("Cancel send")
        }
        .padding(.vertical, 12)
    }
}
