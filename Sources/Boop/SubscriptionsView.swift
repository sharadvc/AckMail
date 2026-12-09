import AppKit
import SwiftUI

private enum SubscriptionActionResult: Equatable {
    case success(String)
    case error(String)
    case info(String)
}

private struct SubscriptionBanner: Equatable, Identifiable {
    let id = UUID()
    let sender: String
    let result: SubscriptionActionResult
}

struct SubscriptionsView: View {
    @ObservedObject var model: AppModel
    @State private var showingUnsubscribed = false
    @State private var banner: SubscriptionBanner?
    @State private var rowResults: [String: SubscriptionActionResult] = [:]
    @State private var recentlyUnsubscribedIDs: Set<String> = []
    @State private var bannerDismissTask: Task<Void, Never>?

    private let successTint = Color(red: 0.16, green: 0.68, blue: 0.44)
    private let errorTint = Color(red: 0.86, green: 0.24, blue: 0.22)

    private var rows: [MailSubscription] {
        model.subscriptions.filter { sub in
            let isUnsub = model.isUnsubscribed(sub)
            if showingUnsubscribed { return isUnsub }
            // Keep just-unsubscribed rows visible briefly so the user sees the inline green success state
            return !isUnsub || recentlyUnsubscribedIDs.contains(sub.id)
        }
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
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(errorTint)
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(errorTint)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(errorTint.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(errorTint.opacity(0.22)))
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            }

            if let banner {
                bannerView(banner)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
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
                            SubscriptionRow(
                                model: model,
                                subscription: subscription,
                                unsubscribed: model.isUnsubscribed(subscription),
                                result: rowResults[subscription.id],
                                onResult: { result in
                                    handleResult(result, for: subscription)
                                }
                            )
                        }
                    }
                    .padding(18)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.canvas)
        .animation(.easeOut(duration: 0.2), value: banner)
        .task {
            if !model.subscriptionsScanned && !model.subscriptionScanning {
                _ = await model.scanSubscriptions()
            }
        }
    }

    private func handleResult(_ result: SubscriptionActionResult, for subscription: MailSubscription) {
        rowResults[subscription.id] = result
        withAnimation(.easeOut(duration: 0.18)) {
            banner = SubscriptionBanner(sender: subscription.sender, result: result)
        }
        bannerDismissTask?.cancel()
        if case .success = result {
            recentlyUnsubscribedIDs.insert(subscription.id)
            let subID = subscription.id
            Task {
                try? await Task.sleep(for: .seconds(2.4))
                _ = withAnimation(.easeOut(duration: 0.25)) {
                    recentlyUnsubscribedIDs.remove(subID)
                }
            }
            bannerDismissTask = Task {
                try? await Task.sleep(for: .seconds(5.0))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { banner = nil }
            }
        } else if case .info = result {
            bannerDismissTask = Task {
                try? await Task.sleep(for: .seconds(5.0))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { banner = nil }
            }
        }
    }

    @ViewBuilder
    private func bannerView(_ item: SubscriptionBanner) -> some View {
        let (icon, title, detail, tint): (String, String, String, Color) = {
            switch item.result {
            case .success(let text):
                return ("checkmark.circle.fill", "Unsubscribed from \(item.sender)", text, successTint)
            case .error(let text):
                return ("exclamationmark.triangle.fill", "Could not unsubscribe from \(item.sender)", text, errorTint)
            case .info(let text):
                return ("arrow.up.right.circle.fill", "Opened unsubscribe page for \(item.sender)", text, Theme.accent)
            }
        }()

        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if case .success = item.result, !showingUnsubscribed {
                Button("View unsubscribed") {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showingUnsubscribed = true
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Button {
                bannerDismissTask?.cancel()
                withAnimation(.easeOut(duration: 0.15)) { banner = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss banner")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 1))
    }
}

private struct SubscriptionRow: View {
    @ObservedObject var model: AppModel
    let subscription: MailSubscription
    let unsubscribed: Bool
    let result: SubscriptionActionResult?
    let onResult: (SubscriptionActionResult) -> Void

    @State private var working = false
    @State private var confirmArchive = false

    private let successTint = Color(red: 0.16, green: 0.68, blue: 0.44)
    private let errorTint = Color(red: 0.86, green: 0.24, blue: 0.22)

    private var accountName: String { model.account(subscription.accountID)?.email ?? "Disconnected account" }
    private var method: String {
        if subscription.oneClickURL != nil { return "One-click unsubscribe" }
        if subscription.mailtoURL != nil { return "Email unsubscribe" }
        if subscription.webpageURL != nil { return "Unsubscribe page" }
        return "No supported unsubscribe link"
    }

    private var hasError: Bool {
        if case .error = result { return true }
        return false
    }

    private var borderColor: Color {
        switch result {
        case .success: return successTint.opacity(0.45)
        case .error: return errorTint.opacity(0.45)
        case .info: return Theme.accent.opacity(0.35)
        case nil: return Theme.hairline
        }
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

                if let result {
                    statusPill(result)
                        .padding(.top, 2)
                }

                HStack(spacing: 8) { actions }
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(borderColor, lineWidth: result == nil ? 1 : 1.25))
    }

    @ViewBuilder
    private func statusPill(_ status: SubscriptionActionResult) -> some View {
        let (icon, text, tint): (String, String, Color) = {
            switch status {
            case .success(let msg): return ("checkmark.circle.fill", msg, successTint)
            case .error(let msg): return ("exclamationmark.triangle.fill", msg, errorTint)
            case .info(let msg): return ("info.circle.fill", msg, Theme.accent)
            }
        }()

        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder private var actions: some View {
        if unsubscribed {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("Unsubscribed")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(successTint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(successTint.opacity(0.12), in: Capsule())
        } else if subscription.oneClickURL != nil || subscription.mailtoURL != nil {
            Button {
                unsubscribe()
            } label: {
                HStack(spacing: 5) {
                    if working {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: hasError ? "arrow.clockwise" : "envelope.badge.shield.half.filled")
                    }
                    Text(working ? "Unsubscribing…" : (hasError ? "Retry unsubscribe" : "Unsubscribe"))
                }
            }
            .buttonStyle(.bordered)
            .disabled(working)

            // If one-click failed and a webpage fallback exists, offer it directly
            if hasError, subscription.webpageURL != nil {
                Button("Open unsubscribe page", systemImage: "arrow.up.right") {
                    openWebpage()
                }
                .buttonStyle(.bordered)
                .disabled(working)
            }
        } else if subscription.webpageURL != nil {
            Button("Open unsubscribe page", systemImage: "arrow.up.right") {
                openWebpage()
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

    private func openWebpage() {
        do {
            try model.openUnsubscribePage(subscription.id)
            onResult(.info("Finish the request in your browser, then rescan to update this list."))
        } catch let caught {
            onResult(.error(caught.localizedDescription))
        }
    }

    private func unsubscribe() {
        working = true
        Task {
            do {
                let msg = try await model.unsubscribeSubscription(subscription.id)
                onResult(.success(msg))
            } catch {
                onResult(.error(error.localizedDescription))
            }
            working = false
        }
    }
}
