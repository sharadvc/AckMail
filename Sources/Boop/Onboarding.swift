import SwiftUI

/// A resumable setup flow. Detection never claims a CLI is signed in or imports credentials.
enum OnboardingStep: Int, CaseIterable {
    case accounts, assistant, ready
    static func restored(_ value: Int) -> Self { Self(rawValue: value) ?? .accounts }
    var title: String { switch self { case .accounts: return "Connect email"; case .assistant: return "Choose your AI"; case .ready: return "Make it yours" } }
    var symbol: String { switch self { case .accounts: return "envelope"; case .assistant: return "sparkles"; case .ready: return "checkmark.shield" } }
}

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @Binding var isPresented: Bool
    @AppStorage("boop.onboarding.completed") private var onboardingCompleted = false
    @AppStorage("ackmail.onboarding.step") private var savedStep = 0
    @State private var showingAccountSetup = false
    @State private var installed: [Assistant.Engine] = []
    @State private var selectedEngine: Assistant.Engine?
    @State private var detecting = true
    @State private var testing = false
    @State private var connectionStatus: String?
    @State private var testSucceeded = false
    @State private var contactsStatus: String?
    @State private var testTask: Task<Void, Never>?
    @State private var testToken = UUID()
    @State private var ollamaModels: [String] = []
    @State private var loadingOllama = false
    private var step: OnboardingStep { .restored(savedStep) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                BrandLogo(size: 44)
                Text("A good start\nfor your inbox.")
                    .font(.system(size: 28, weight: .bold, design: .rounded)).fixedSize(horizontal: false, vertical: true)
                Text("Your accounts. Your AI. Your choice.").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                ForEach(OnboardingStep.allCases, id: \.rawValue) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.rawValue < step.rawValue ? "checkmark.circle.fill" : item.symbol)
                            .foregroundStyle(item == step ? Theme.accent : Theme.secondary).frame(width: 22)
                        Text(LocalizedStringKey(item.title)).font(.system(size: 12, weight: item == step ? .semibold : .regular))
                    }.opacity(item.rawValue > step.rawValue ? 0.55 : 1)
                }
                Spacer()
                Label("Passwords stay in Keychain", systemImage: "lock.shield").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            .padding(26).frame(width: 245, alignment: .leading).frame(maxHeight: .infinity).background(Theme.sidebar)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("SETUP · \(step.rawValue + 1) OF 3").font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(Theme.secondary)
                    Spacer()
                    Button("Set up later") { finish() }.buttonStyle(.plain).foregroundStyle(Theme.secondary)
                }
                Text(LocalizedStringKey(step.title)).font(.system(size: 24, weight: .semibold))
                Group {
                    if step == .accounts && showingAccountSetup {
                        accountSetup
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                switch step {
                                case .accounts: accountContent
                                case .assistant: assistantContent
                                case .ready: readyContent
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                        }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                HStack {
                    if step != .accounts {
                        Button("Back") { advance(to: OnboardingStep(rawValue: step.rawValue - 1) ?? .accounts) }.buttonStyle(.plain).disabled(testing)
                    }
                    Spacer()
                    if !showingAccountSetup || step != .accounts {
                        Button(step == .ready ? "Open AckMail" : (step == .accounts && model.accounts.isEmpty ? "Continue without email" : "Continue")) {
                            if step == .ready { finish() }
                            else {
                                if step == .assistant { model.aiEngine = selectedEngine }
                                advance(to: OnboardingStep(rawValue: step.rawValue + 1) ?? .ready)
                            }
                        }.buttonStyle(PrimaryActionStyle()).disabled(testing).keyboardShortcut(.defaultAction)
                    }
                }
            }.padding(26).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.canvas).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .interactiveDismissDisabled()
        .task {
            selectedEngine = model.aiEngine
            installed = (try? await AppModel.background { Assistant.installed }) ?? []
            if selectedEngine == nil { selectedEngine = installed.first }
            detecting = false
        }
        .onDisappear { cancelTest() }
        .onChange(of: selectedEngine) { _, _ in connectionStatus = nil; testSucceeded = false }
    }

    private var accountSetup: some View {
        AddAccountView(model: model, onCancel: { showingAccountSetup = false }, onConnected: { _ in
            showingAccountSetup = false
            advance(to: .assistant)
        })
    }

    @ViewBuilder private var accountContent: some View {
        Text("Connect with your provider’s sign-in or app password. Existing accounts from AckMail appear below; other mail apps’ passwords are not imported.")
            .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        if showingAccountSetup {
            AddAccountView(model: model, onCancel: { showingAccountSetup = false }, onConnected: { _ in
                showingAccountSetup = false
                advance(to: .assistant)
            })
        } else {
            ForEach(model.accounts) { account in accountStatus(account) }
            Button { showingAccountSetup = true } label: { Label("Connect an email account", systemImage: "plus") }
                .buttonStyle(PrimaryActionStyle())
            Text("Gmail · iCloud · Outlook / Microsoft 365 · Yahoo · Fastmail · Proton Bridge · IMAP")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Your inbox appears first. Older messages and other folders continue downloading in the background.")
                .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var assistantContent: some View {
        Text("Use an AI tool already installed on this Mac. Detection checks executable locations; sign-in and model access are checked only when you press Test connection.")
            .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        if detecting { ProgressView("Finding installed AI tools…").controlSize(.small) }
        else {
            let choices = installed + (model.aiEngine.map { $0.isAPI ? [$0] : [] } ?? [])
            ForEach(choices) { engine in
                Button { selectedEngine = engine } label: {
                    HStack(spacing: 12) {
                        EngineLogo(engine: engine, size: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(engine.title).font(.system(size: 13, weight: .semibold))
                            Text(engine.isAPI ? "Previously selected API provider" : "Installed · sign-in not yet checked")
                                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Image(systemName: selectedEngine == engine ? "checkmark.circle.fill" : "circle").foregroundStyle(selectedEngine == engine ? Theme.accent : Theme.secondary)
                    }.padding(15)
                        .background(selectedEngine == engine ? Theme.accent.opacity(0.07) : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selectedEngine == engine ? Theme.accent.opacity(0.4) : Theme.hairline))
                }.buttonStyle(.plain).disabled(testing).accessibilityAddTraits(selectedEngine == engine ? .isSelected : [])
            }
            if choices.isEmpty {
                Label("No supported AI tool was found", systemImage: "info.circle").font(.system(size: 13, weight: .medium))
                Text("You can still use all mail features. Install Claude Code, Codex, Gemini CLI or Ollama, or add an API key in Settings → AI Assistant later.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button("Set up AI later") { selectedEngine = nil }.buttonStyle(.plain).foregroundStyle(Theme.accent).disabled(testing)
            if selectedEngine == .ollama {
                Button(loadingOllama ? "Checking local models…" : "Find installed Ollama models") {
                    loadingOllama = true
                    Task {
                        ollamaModels = await Assistant.discoverOllamaModels()
                        loadingOllama = false
                        if (model.aiModels["ollama"] ?? "").isEmpty, let first = ollamaModels.first { model.aiModels["ollama"] = first }
                    }
                }.buttonStyle(.bordered).disabled(loadingOllama || testing)
                if !ollamaModels.isEmpty {
                    Picker("Local model", selection: Binding(get: { model.aiModels["ollama"] ?? "" }, set: { model.aiModels["ollama"] = $0 })) {
                        Text("Choose a model").tag("")
                        ForEach(ollamaModels, id: \.self) { Text($0).tag($0) }
                    }
                }
                Text("Ollama must be running. Only already installed models are listed; nothing is downloaded.").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            HStack {
                Button(testing ? "Testing…" : "Test connection") { testConnection() }.buttonStyle(.bordered).disabled(testing || selectedEngine == nil || (selectedEngine == .ollama && (model.aiModels["ollama"] ?? "").isEmpty))
                if testing { ProgressView().controlSize(.small); Button("Stop waiting") { cancelTest() }.buttonStyle(.plain) }
                Button("Scan again") {
                    detecting = true
                    Task { installed = (try? await AppModel.background { Assistant.installed }) ?? []; detecting = false }
                }.buttonStyle(.plain).disabled(testing)
            }
            if let connectionStatus {
                Label(connectionStatus, systemImage: testSucceeded ? "checkmark.circle" : "info.circle")
                    .font(.system(size: 11)).foregroundStyle(testSucceeded ? Color.green : Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("The test sends only a short test prompt, with no mail. Installed CLIs can use their existing login; AckMail does not copy their tokens.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var readyContent: some View {
        ForEach(model.accounts) { account in accountStatus(account) }
        if model.accounts.isEmpty { Text("No email account connected yet. Add one from the sidebar when you’re ready.").font(.system(size: 12)).foregroundStyle(Theme.secondary) }
        VStack(alignment: .leading, spacing: 12) {
            Label("Mail sync runs directly with your provider", systemImage: "lock.shield").font(.system(size: 12, weight: .semibold))
            Toggle("Allow AckAI to read message contents when I ask", isOn: $model.assistantReadsBodies).font(.system(size: 12))
            Text("The selected AI provider receives the mail context needed for your requests. Categories and importance estimates run locally; no AI provider is used for sorting.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Enable sender photos from Contacts") {
                ContactPhotoStore.requestAccess { granted, error in
                    UserDefaults.standard.set(granted, forKey: "useContactPhotos")
                    NotificationCenter.default.post(name: .ackmailContactsAccessChanged, object: nil)
                    contactsStatus = granted ? "Contact photos enabled." : (error ?? "Contacts access was not granted. You can enable it later in Settings.")
                }
            }.buttonStyle(.bordered)
            if let contactsStatus { Text(contactsStatus).font(.system(size: 11)).foregroundStyle(Theme.secondary) }
        }.padding(15).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        Text("Important uses your corrections, account stars, and direct conversation or request signals. Every category can be corrected from a message’s menu. Nothing is moved to Junk by these estimates.")
            .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func accountStatus(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                ProviderMark(preset: account.preset, size: 24)
                Text(account.email).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                if model.loading || model.backfilling.contains(account.id) { ProgressView().controlSize(.small) }
            }
            if let error = model.errors[account.id] ?? model.backfillErrors[account.id] {
                Text(error).font(.system(size: 11)).foregroundStyle(Theme.warning).lineLimit(3)
                Button("Retry sync") { Task { await model.retrySync(for: account) } }.buttonStyle(.plain).foregroundStyle(Theme.accent).disabled(model.loading)
            } else {
                Text(model.syncProgress[account.id] ?? (model.backfilling.contains(account.id) ? "Downloading older mail…" : (model.lastAccountSync[account.id] == nil ? "Waiting for the first inbox sync…" : "Inbox synced · \(model.loadedCount(for: account.id).formatted()) messages indexed")))
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(13).background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func cancelTest() {
        testToken = UUID()
        testTask?.cancel()
        testing = false
    }
    private func testConnection() {
        guard let engine = selectedEngine else { return }
        testing = true; connectionStatus = nil
        let token = UUID(); testToken = token
        testTask = Task {
            defer { if testToken == token { testing = false } }
            do {
                let result = try await Assistant.run("Reply with the single word OK. Do not use tools or read any files.", engine: engine, timeout: 30)
                guard testToken == token, !Task.isCancelled else { return }
                testSucceeded = !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                connectionStatus = testSucceeded ? "Provider responded. Your AI connection works." : "No response received. Check the tool’s sign-in in Terminal."
            } catch {
                guard testToken == token, !Task.isCancelled else { return }
                testSucceeded = false; connectionStatus = error.localizedDescription
            }
        }
    }
    private func advance(to step: OnboardingStep) {
        withAnimation(.easeInOut(duration: 0.18)) { savedStep = step.rawValue }
    }
    private func finish() {
        cancelTest()
        onboardingCompleted = true
        model.detail = .home
        isPresented = false
    }
}
