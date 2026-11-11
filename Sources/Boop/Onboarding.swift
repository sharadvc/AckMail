import SwiftUI

/// First launch setup. It reuses the normal account connection flow so providers
/// and credentials are handled exactly as they are from Settings.
struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @Binding var isPresented: Bool
    @AppStorage("boop.onboarding.completed") private var onboardingCompleted = false
    @State private var showingAccountSetup = false

    var body: some View {
        HStack(spacing: 0) {
            introPanel
                .frame(width: 290)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            setupPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .interactiveDismissDisabled()
        .onChange(of: model.accounts.count) { _, count in
            guard count > 0 else { return }
            finishOnboarding()
        }
    }

    private var introPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrandLogo(size: 42)
                .padding(.bottom, 28)
            Text("Email,\nall in one place.")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .tracking(-0.7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)
            Text("A calmer inbox with fast search, thoughtful AI, and your accounts kept under your control.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 24)

            featureRow("tray.full", title: "One unified inbox", detail: "Bring your mail accounts together")
            featureRow("lock.shield", title: "Private by design", detail: "Connections and credentials stay local")
            featureRow("sparkles", title: "AI when you need it", detail: "Choose a model and keep control")

            Spacer(minLength: 12)
            HStack(spacing: 8) {
                ForEach(Preset.allCases) { provider in
                    ProviderMark(preset: provider, size: 21)
                        .help(provider.title)
                }
            }
            Text("Gmail, Outlook, Proton Bridge, iCloud and more")
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondary)
                .padding(.top, 7)
        }
        .padding(28)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.sidebar)
    }

    private var setupPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if showingAccountSetup {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { showingAccountSetup = false }
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondary)
                } else {
                    Text("WELCOME TO ACKMAIL")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Set up later") { finishOnboarding() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.bottom, 20)

            if showingAccountSetup {
                Text("Connect your email")
                    .font(.system(size: 21, weight: .semibold))
                    .padding(.bottom, 8)
                    Text("Choose a provider and sign in. You can add more accounts any time in AckMail.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .padding(.bottom, 14)
                AddAccountView(model: model, onCancel: {
                    withAnimation(.easeInOut(duration: 0.18)) { showingAccountSetup = false }
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                Spacer(minLength: 12)
                Text("Your inbox,\nready in a minute.")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .tracking(-0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                Text("Connect an account to start syncing. AckMail will bring your messages, folders, and unread counts into one place.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 22)

                VStack(alignment: .leading, spacing: 12) {
                    onboardingPoint("checkmark.circle.fill", "Read and organize mail from one place")
                    onboardingPoint("checkmark.circle.fill", "Search and sync continue in the background")
                    onboardingPoint("checkmark.circle.fill", "Add or remove accounts whenever you want")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))

                Spacer(minLength: 16)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showingAccountSetup = true }
                } label: {
                    HStack(spacing: 8) {
                        Text("Connect an account")
                        Image(systemName: "arrow.right")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                Text("Your email provider will handle sign-in securely.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 9)
            }
        }
        .padding(26)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func featureRow(_ symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title)).font(.system(size: 12, weight: .semibold))
                Text(LocalizedStringKey(detail)).font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.bottom, 15)
    }

    private func onboardingPoint(_ symbol: String, _ text: String) -> some View {
        Label(LocalizedStringKey(text), systemImage: symbol)
            .font(.system(size: 11))
            .foregroundStyle(Theme.secondary)
            .labelStyle(.titleAndIcon)
    }

    private func finishOnboarding() {
        onboardingCompleted = true
        model.detail = .home
        isPresented = false
    }
}
