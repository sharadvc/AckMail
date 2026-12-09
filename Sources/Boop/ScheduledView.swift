import SwiftUI

/// Mail queued to send later. Boop's timer sends each item once it is due.
struct ScheduledView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Scheduled")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .tracking(-0.3)
                    if !model.scheduled.isEmpty {
                        Text("\(model.scheduled.count)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                Text("Keep AckMail open and your Mac awake and online. If unavailable at the scheduled time, sending may be delayed until it returns.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 16)

            Rectangle().fill(Theme.hairline).frame(height: 1)

            if let error = model.scheduledQueueError {
                ContentUnavailableView {
                    Label("Send queue unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.scheduled.isEmpty {
                ContentUnavailableView {
                    Label("Nothing scheduled", systemImage: "clock")
                } description: {
                    Text("Use Schedule in the composer or ask AckAI to send later.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(model.scheduled) { item in
                            row(item)
                        }
                    }
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas)
    }

    private func row(_ s: ScheduledMail) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Theme.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(s.subject.isEmpty ? "(No subject)" : s.subject)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Text("To \(s.to)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Label(s.sendAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                if let e = s.lastError {
                    Text("Send did not complete: \(e). Check Sent before trying again.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.warning)
                        .lineLimit(2)
                } else if s.lastTried != nil {
                    Text("Delivery may be uncertain. Check Sent before trying again.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.warning)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if model.sendingItemID == s.id {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Sending…").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                }
            } else {
                Button("Edit") { model.restoreScheduled(s) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(role: .destructive) { model.cancelScheduled(s) } label: {
                    Image(systemName: "xmark.circle")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(ReaderToolButtonStyle())
                .help("Cancel send")
                .accessibilityLabel("Cancel scheduled send")
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}
