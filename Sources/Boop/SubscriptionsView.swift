import AppKit
import SwiftUI

struct SubscriptionsView: View {
    @ObservedObject var model: AppModel
    @State private var showingUnsubscribed = false

    private var rows: [MailSubscription] {
        model.subscriptions.filter { model.isUnsubscribed($0) == showingUnsubscribed }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Subscriptions").font(.system(size: 23, weight: .semibold))
                    Text("Mailing lists found from List-Unsubscribe headers in your inbox.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button {
                    Task { _ = await model.scanSubscriptions() }
                } label: {
                    Label(model.subscriptionScanning ? "Scanning…" : "Rescan inboxes", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.subscriptionScanning || model.accounts.isEmpty)
            }
            .padding(22)

            if model.subscriptionScanning || !model.subscriptionScanStatus.isEmpty {
                HStack(spacing: 10) {
                    if model.subscriptionScanning { ProgressView().controlSize(.small) }
                    Text(model.subscriptionScanStatus).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            }
            if let error = model.subscriptionScanError {
                Text(error).font(.system(size: 11)).foregroundStyle(Theme.warning)
                    .padding(.horizontal, 22).padding(.bottom, 12)
            }

            Picker("Subscription status", selection: $showingUnsubscribed) {
                Text("Active (\(model.subscriptions.filter { !model.isUnsubscribed($0) }.count))").tag(false)
                Text("Unsubscribed (\(model.subscriptions.filter { model.isUnsubscribed($0) }.count))").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
            .padding(.horizontal, 22)
            .padding(.bottom, 12)

            Divider()
            if rows.isEmpty {
                ContentUnavailableView {
                    Label(showingUnsubscribed ? "No unsubscribed lists" : "No subscriptions found", systemImage: "envelope.badge")
                } description: {
                    Text(showingUnsubscribed
                         ? "Lists you unsubscribe from will appear here."
                         : (model.subscriptionScanning ? "Scanning your inbox headers…" : "Rescan your inboxes to discover mailing lists."))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(rows) { subscription in
                            SubscriptionRow(model: model, subscription: subscription,
                                            unsubscribed: model.isUnsubscribed(subscription))
                        }
                    }
                    .padding(18)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.canvas)
        .task {
            if !model.subscriptionsScanned && !model.subscriptionScanning {
                _ = await model.scanSubscriptions()
            }
        }
    }
}

private struct SubscriptionRow: View {
    @ObservedObject var model: AppModel
    let subscription: MailSubscription
    let unsubscribed: Bool
    @State private var working = false
    @State private var message: String?
    @State private var error: String?
    @State private var confirmArchive = false

    private var accountName: String { model.account(subscription.accountID)?.email ?? "Disconnected account" }
    private var method: String {
        if subscription.oneClickURL != nil { return "One-click unsubscribe" }
        if subscription.mailtoURL != nil { return "Email unsubscribe" }
        if subscription.webpageURL != nil { return "Unsubscribe page" }
        return "No supported unsubscribe link"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MailAvatar(name: subscription.sender, email: subscription.fromAddr, size: 38)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(subscription.sender).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(subscription.latestDate.map(shortDate) ?? "")
                        .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                }
                Text(subscription.latestSubject).font(.system(size: 12)).lineLimit(1)
                Text("\(accountName) · \(subscription.messageCount) message\(subscription.messageCount == 1 ? "" : "s") · Opened \(model.openCount(for: subscription)) times · \(method)")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                if let error {
                    Text(error).font(.system(size: 10)).foregroundStyle(Theme.warning).lineLimit(2)
                } else if let message {
                    Text(message).font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(2)
                }
                HStack(spacing: 8) { actions }
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline))
    }

    @ViewBuilder private var actions: some View {
            if unsubscribed {
                Label("Unsubscribed", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.secondary)
            } else if subscription.oneClickURL != nil || subscription.mailtoURL != nil {
                Button(working ? "Working…" : "Unsubscribe", systemImage: "envelope.badge.shield.half.filled") {
                    unsubscribe()
                }
                .buttonStyle(.bordered)
                .disabled(working)
            } else if subscription.webpageURL != nil {
                Button("Open unsubscribe page", systemImage: "arrow.up.right") {
                    do {
                        try model.openUnsubscribePage(subscription.id)
                        message = "Finish the request in your browser, then rescan to update this list."
                    } catch let caught { error = caught.localizedDescription }
                }
                .buttonStyle(.bordered)
            }
            if !unsubscribed && subscription.messageCount > 0 {
                Button("Archive all", systemImage: "archivebox") { confirmArchive = true }
                    .buttonStyle(.bordered)
                    .disabled(working || model.bulkWorking || !model.subscriptionsScanned)
                    .help("Archive every currently synced inbox message from this sender")
                    .confirmationDialog("Archive \(subscription.messageCount) messages from \(subscription.sender)?",
                                        isPresented: $confirmArchive, titleVisibility: .visible) {
                        Button("Archive All", role: .destructive) {
                            working = true
                            Task {
                                await model.archiveSubscriptionMail(subscription)
                                working = false
                            }
                        }
                    } message: {
                        Text("AckMail will move matching messages from this account’s inbox to Archive. You can undo the move for a short time.")
                    }
            }
    }

    private func unsubscribe() {
        working = true
        error = nil
        message = nil
        Task {
            do { message = try await model.unsubscribeSubscription(subscription.id) }
            catch { self.error = error.localizedDescription }
            working = false
        }
    }
}
