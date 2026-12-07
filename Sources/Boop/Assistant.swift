import Foundation
import Darwin

/// Runs the user's own AI command-line tools (Claude Code, Codex, Gemini CLI) for drafting and summarising.
/// The tool only sees the text Boop passes it. It never sends or moves mail.
enum Assistant {
    enum ModelTier: String, Codable, Equatable {
        case small
        case large
    }

    // AckMail owns tool execution. Never inherit the CLI's tools, MCP or hooks.
    // Unsupported switches fail closed rather than retrying with weaker isolation.
    static let codexIsolationArguments: [String] = [
        "exec", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "--ignore-rules",
        "-s", "read-only", "-c", "web_search=disabled",
        "--disable", "goals", "--disable", "shell_tool", "--disable", "unified_exec",
        "--disable", "apps", "--disable", "plugins", "--disable", "hooks",
        "--disable", "multi_agent", "--disable", "multi_agent_v2",
        "--disable", "browser_use", "--disable", "browser_use_external",
        "--disable", "computer_use", "--disable", "view_image", "--disable", "image_generation"
    ]

    static let claudeIsolationSettings = #"{"disableAllHooks":true}"#
    static let claudeIsolationArguments: [String] = [
        "--safe-mode", "--tools", "", "--no-session-persistence",
        "--disable-slash-commands", "--strict-mcp-config"
    ]

    enum Engine: String, CaseIterable, Identifiable {
        case claude, codex, gemini
        case openAIAPI, anthropicAPI, geminiAPI
        var id: String { rawValue }
        var title: String {
            switch self {
            case .claude: return "Claude Code"
            case .codex: return "Codex"
            case .gemini: return "Gemini ACP"
            case .openAIAPI: return "OpenAI API"
            case .anthropicAPI: return "Anthropic API"
            case .geminiAPI: return "Gemini API"
            }
        }
        var symbol: String {
            switch self {
            case .claude: return "text.bubble.fill"
            case .codex: return "chevron.left.forwardslash.chevron.right"
            case .gemini: return "diamond.fill"
            case .openAIAPI: return "sparkle"
            case .anthropicAPI: return "text.bubble"
            case .geminiAPI: return "diamond"
            }
        }
        var isAPI: Bool { [.openAIAPI, .anthropicAPI, .geminiAPI].contains(self) }
        var isCLI: Bool { [.claude, .codex, .gemini].contains(self) }
        var speedBadge: String {
            if isAPI { return "Direct API · Fast" }
            if self == .gemini { return "ACP · Streaming" }
            return "Advanced · CLI (slower)"
        }
        var apiKeyID: String? {
            switch self {
            case .openAIAPI: return "ai.apiKey.openai"
            case .anthropicAPI: return "ai.apiKey.anthropic"
            case .geminiAPI: return "ai.apiKey.gemini"
            default: return nil
            }
        }
        var endpointHost: String? {
            switch self {
            case .openAIAPI: return "api.openai.com"
            case .anthropicAPI: return "api.anthropic.com"
            case .geminiAPI: return "generativelanguage.googleapis.com"
            default: return nil
            }
        }
        var endpointURL: URL? {
            switch self {
            case .openAIAPI: return URL(string: "https://api.openai.com/v1/responses")
            case .anthropicAPI: return URL(string: "https://api.anthropic.com/v1/messages")
            case .geminiAPI:
                let allowedModelCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
                let model = (self.model ?? "gemini-2.5-flash").addingPercentEncoding(withAllowedCharacters: allowedModelCharacters) ?? "gemini-2.5-flash"
                return URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")
            default: return nil
            }
        }
        /// Model names the user picked for this engine ("" or missing = the CLI's default).
        /// CLI tools use their own configured model unless the user overrides it.
        var model: String? {
            let m = (UserDefaults.standard.dictionary(forKey: "aiModels") as? [String: String])?[rawValue]?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if !m.isEmpty { return m }
            switch self {
            case .openAIAPI: return "gpt-4o"
            case .anthropicAPI: return "claude-sonnet-4-5"
            case .geminiAPI: return "gemini-2.5-pro"
            default: return nil
            }
        }

        /// Two-tier model selection: SMALL for classification/extraction/routing, LARGE for drafting/reasoning.
        func model(for tier: ModelTier) -> String? {
            let key = tier == .small ? "aiSmallModels" : "aiModels"
            let configured = (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[rawValue]?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if !configured.isEmpty { return configured }
            guard tier == .small else { return model }
            switch self {
            case .anthropicAPI: return "claude-3-5-haiku-latest"
            case .openAIAPI: return "gpt-4o-mini"
            case .geminiAPI: return "gemini-2.5-flash"
            default: return model
            }
        }
        func arguments(_ prompt: String, outputFile: String? = nil, modelOverride: String? = nil) -> [String] {
            let m = (modelOverride ?? model).map { [$0] } ?? []
            switch self {
            // Boop runs its own tool loop, so the CLI needs no tools, MCP servers, plugins or saved sessions.
            // That cuts a few seconds of start-up per call. --bare is not used because it drops login.
            case .claude:
                var arguments: [String] = []
                if !m.isEmpty { arguments.append("--model"); arguments.append(contentsOf: m) }
                arguments.append(contentsOf: Assistant.claudeIsolationArguments)
                arguments.append(contentsOf: ["--settings", Assistant.claudeIsolationSettings, "-p"])
                if !prompt.isEmpty { arguments.append(prompt) }
                return arguments
            case .codex:
                let effort = UserDefaults.standard.string(forKey: "codexEffort") ?? ""
                let validEfforts = ["minimal", "low", "medium", "high", "xhigh", "max", "ultra"]
                let config = validEfforts.contains(effort) ? ["-c", "model_reasoning_effort=\(effort)"] : []
                let output = outputFile.map { ["--output-last-message", $0] } ?? []
                var arguments: [String] = Assistant.codexIsolationArguments
                arguments.append(contentsOf: ["-C", NSTemporaryDirectory()])
                arguments.append(contentsOf: config)
                if !m.isEmpty { arguments.append("-m"); arguments.append(contentsOf: m) }
                arguments.append(contentsOf: output)
                arguments.append(prompt)
                return arguments
            case .gemini: return (m.isEmpty ? [] : ["-m"] + m) + ["-p", prompt]
            case .openAIAPI, .anthropicAPI, .geminiAPI: return []
            }
        }
    }

    enum AIError: LocalizedError {
        case noEngine
        case failed(String)
        var errorDescription: String? {
            switch self {
            case .noEngine: return "No AI provider is configured. Install a local AI tool or add an API key in Settings → AI Assistant."
            case .failed(let m): return m
            }
        }
    }

    private final class DataBox {
        private(set) var data = Data()
        private(set) var exceeded = false
        func drain(_ handle: FileHandle, limit: Int) {
            while let chunk = try? handle.read(upToCount: 16 * 1024), !chunk.isEmpty {
                let remaining = max(0, limit - data.count)
                if chunk.count > remaining { exceeded = true }
                if remaining > 0 { data.append(chunk.prefix(remaining)) }
            }
        }
    }

    private final class FlagBox {
        private let lock = NSLock()
        private var storage = false
        var value: Bool {
            get { lock.lock(); defer { lock.unlock() }; return storage }
            set { lock.lock(); storage = newValue; lock.unlock() }
        }
    }

    /// `codex exec` writes progress and the assembled prompt to stdout in some
    /// releases. Its last-message file is the only channel that is safe to show
    /// in a conversation.
    static func isRunTranscript(_ text: String) -> Bool {
        let prefix = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1_200).lowercased()
        return prefix.hasPrefix("openai codex")
            || (prefix.contains("workdir:") && prefix.contains("sandbox:") && prefix.contains("approval:"))
            || (prefix.contains("reasoning effort:") && prefix.contains("session id:"))
    }

    static let searchDirs: [String] = ["~/.local/bin", "~/bin", "~/.local/share/mise/shims", "~/.asdf/shims",
                                        "~/.volta/bin", "~/.bun/bin", "~/.npm-global/bin", "~/.cargo/bin",
                                        "~/.claude/local", "~/.codex/bin", "/opt/homebrew/bin", "/usr/local/bin",
                                        "/opt/local/bin", "/usr/bin", "/bin"]
        .map { NSString(string: $0).expandingTildeInPath }

    /// Keep model CLIs functional while preventing unrelated app environment values
    /// (tokens, proxy settings, diagnostics) from being inherited by child processes.
    private static func cliEnvironment(executable: String? = nil) -> [String: String] {
        let source = ProcessInfo.processInfo.environment
        var paths = searchDirs
        if let executable {
            let directory = URL(fileURLWithPath: executable).deletingLastPathComponent().path
            if !paths.contains(directory) { paths.insert(directory, at: 0) }
        }
        var result: [String: String] = [
            "PATH": paths.joined(separator: ":"),
            "HOME": source["HOME"] ?? NSHomeDirectory(),
        ]
        for key in ["TMPDIR", "LANG", "LC_ALL", "XDG_CONFIG_HOME", "CODEX_HOME"] {
            if let value = source[key] { result[key] = value }
        }
        return result
    }

    /// File discovery only: never invokes login shells or reads another app's credential files.
    static func executablePath(named name: String, directories: [String]) -> String? {
        for directory in directories {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name).path
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory), !isDirectory.boolValue,
               FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    static func path(for e: Engine) -> String? {
        guard !e.isAPI else { return nil }
        let environmentPaths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let nvm = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".nvm/versions/node")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? []).sorted().reversed().prefix(32)
        let nodeBins = versions.map { nvm.appendingPathComponent($0).appendingPathComponent("bin").path }
        var seen = Set<String>()
        let dirs = (searchDirs + environmentPaths + nodeBins).filter { seen.insert($0).inserted }
        if e == .gemini {
            // Prefer Antigravity ACP (`agy acp`), falling back to `gemini --acp`.
            return executablePath(named: "agy", directories: dirs)
                ?? executablePath(named: "gemini", directories: dirs)
        }
        return executablePath(named: e.rawValue, directories: dirs)
    }

    static var installed: [Engine] { Engine.allCases.filter { !$0.isAPI && path(for: $0) != nil } }
    static var selectable: [Engine] { installed + Engine.allCases.filter(\.isAPI) }
    static var configured: [Engine] { installed + Engine.allCases.filter { $0.apiKeyID.map(Keychain.exists) ?? false } }
    static var preferred: Engine? {
        // Direct streaming API engines first (Anthropic → OpenAI → Gemini), then CLI tools.
        let apiOrder: [Engine] = [.anthropicAPI, .openAIAPI, .geminiAPI]
        if let configuredAPI = apiOrder.first(where: { engine in
            engine.apiKeyID.map(Keychain.exists) ?? false
        }) {
            return configuredAPI
        }
        return installed.first
    }
    static func canRun(_ engine: Engine?) -> Bool {
        guard let engine else { return preferred != nil }
        if engine.isAPI { return engine.apiKeyID.map(Keychain.exists) ?? false }
        return path(for: engine) != nil
    }

    /// Discover Gemini models live from the ACP server's `session/new` handshake.
    static func discoverGeminiModels() async -> (models: [String], note: String) {
        guard let executable = path(for: .gemini) else {
            return ([], "Gemini ACP is not installed. Install Antigravity (`agy`) or Gemini CLI.")
        }
        return await GeminiACPClient.shared.discoverModels(
            executable: executable,
            environment: cliEnvironment(executable: executable)
        )
    }

    static func isTransientError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return ["timed out", "timeout", "429", "rate limit", "overloaded", "502", "503", "504", "529", "network connection was lost", "temporarily unavailable"].contains(where: lower.contains)
    }

    /// Runs one prompt through the chosen engine (or the first installed one) and returns its text output.
    /// All model calls flow through this entry point for unified telemetry, token/cost tracking, streaming, retry, and budget enforcement.
    static func run(_ prompt: String, engine: Engine?, timeout: TimeInterval? = nil,
                    purpose: String = "chat", isBackground: Bool = false,
                    tier: ModelTier = .large, systemPrefix: String? = nil,
                    promptBreakdown: PromptSectionBreakdown? = nil,
                    nativeSession: AssistantNativeToolSession? = nil,
                    requestEvidence: AssistantFixtureRequestEvidence? = nil,
                    onToken: (@Sendable (String) -> Void)? = nil) async throws -> String {
        try Task.checkCancellation()
        guard let selected = engine ?? preferred else { throw AIError.noEngine }
        let trace = AssistantTurnInstrumentation.current
        if !AIConsentStore.hasConsented(engine: selected) {
            guard !isBackground else { throw AIError.failed("Allow this AI provider in an explicit request before using background inference.") }
            let waitStart = trace?.begin()
            let allowed = await AIConsentStore.ensureConsent(for: selected)
            if let trace, let waitStart { trace.end(.approval, since: waitStart) }
            try Task.checkCancellation()
            guard allowed else { throw AIError.failed("AI provider permission was not granted for \(selected.title). No content was sent.") }
        }
        try Task.checkCancellation()
        if case .exceeded(let spent, let cap) = AIUsageTracker.shared.checkBudget() {
            throw AIError.failed("Daily AI usage cap reached ($\(String(format: "%.2f", spent)) / $\(String(format: "%.2f", cap))). Raise the cap in Settings → AI Assistant to continue.")
        }
        if isBackground && !AIUsageTracker.shared.canRunBackgroundCall() {
            throw AIError.failed("Daily background AI call cap reached.")
        }
        let (safePrompt, redactedCount) = SecretRedactor.redact(prompt)
        let engineName = selected.rawValue
        let modelName = selected.model(for: tier) ?? selected.model ?? "default"
        let effectiveTimeout: TimeInterval = timeout ?? {
            if selected.isAPI { return tier == .small ? 45 : 90 }
            return 120
        }()
        let start = CFAbsoluteTimeGetCurrent()
        let signpost = PerfTelemetry.shared.beginInterval("AICall")
        let tokensIn = AIUsageTracker.estimateTokens((systemPrefix ?? "") + safePrompt)
        let firstToken = AssistantFirstTokenClock()

        let wrappedOnToken: (@Sendable (String) -> Void)? = onToken.map { cb in
            { @Sendable chunk in
                firstToken.record(milliseconds: (CFAbsoluteTimeGetCurrent() - start) * 1000)
                cb(chunk)
            }
        }
        #if DEBUG
        let benchmarkUsage = selected == .codex && ProcessInfo.processInfo.environment["BOOP_ACKAI_LIVE_BENCH"] == "1" ? CodexBenchmarkUsage() : nil
        #endif
        var lastError: Error?
        for attempt in 0..<2 {
            do {
                try Task.checkCancellation()
                let roundStart = trace?.begin()
                defer { if let trace, let roundStart { trace.end(.model, since: roundStart) } }
                #if DEBUG
                let result = try await CodexBenchmarkUsage.$current.withValue(benchmarkUsage) {
                    try await runRaw(safePrompt, engine: selected, timeout: effectiveTimeout, tier: tier, systemPrefix: systemPrefix, onToken: wrappedOnToken, nativeSession: nativeSession, requestEvidence: requestEvidence)
                }
                #else
                let result = try await runRaw(safePrompt, engine: selected, timeout: effectiveTimeout, tier: tier, systemPrefix: systemPrefix, onToken: wrappedOnToken, nativeSession: nativeSession, requestEvidence: requestEvidence)
                #endif
                try Task.checkCancellation()
                if AssistantProviderNotice.isFailureResponse(result) { throw AIError.failed(result) }
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                PerfTelemetry.shared.endInterval("AICall", signpost)
                let callTokensIn = nativeSession?.estimatedTokens.input ?? tokensIn
                let tokensOut = nativeSession?.estimatedTokens.output ?? AIUsageTracker.estimateTokens(result)
                let toolCalls = nativeSession?.calls.count ?? (result.components(separatedBy: "<tool ").count - 1)
                let cost = AIUsageTracker.estimateCostUSD(engine: engineName, model: modelName, tokensIn: callTokensIn, tokensOut: tokensOut)
                let usageRecordBase = AICallRecord(
                    id: UUID(), timestamp: Date(), engine: engineName, model: modelName,
                    purpose: purpose, isBackground: isBackground, ttftMs: firstToken.firstMilliseconds, totalMs: elapsedMs,
                    tokensIn: callTokensIn, tokensOut: tokensOut, toolCalls: max(0, toolCalls),
                    estimatedCostUSD: cost, promptBreakdown: promptBreakdown, succeeded: true, error: nil
                )
                #if DEBUG
                var usageRecord = usageRecordBase
                usageRecord.reportedUsage = benchmarkUsage?.snapshot
                #else
                let usageRecord = usageRecordBase
                #endif
                AIUsageTracker.shared.record(usageRecord)
                PromptAuditLog.shared.record(PromptAuditEntry(
                    timestamp: Date(), engine: engineName, model: modelName,
                    systemPrefix: systemPrefix ?? "", userPayload: safePrompt,
                    responsePreview: String(result.prefix(1200)), redactedSecretsCount: redactedCount
                ))
                await AssistantProviderStatus.shared.record(selected, notice: nil)
                return result
            } catch {
                if Task.isCancelled {
                    PerfTelemetry.shared.endInterval("AICall", signpost)
                    throw CancellationError()
                }
                lastError = error
                if attempt == 0 && isTransientError(error.localizedDescription) {
                    try? await Task.sleep(for: .milliseconds(1200))
                    continue
                }
                break
            }
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        PerfTelemetry.shared.endInterval("AICall", signpost)
        let errText = lastError?.localizedDescription ?? "Unknown AI error"
        let usageRecordBase = AICallRecord(
            id: UUID(), timestamp: Date(), engine: engineName, model: modelName,
            purpose: purpose, isBackground: isBackground, ttftMs: firstToken.firstMilliseconds, totalMs: elapsedMs,
            tokensIn: nativeSession?.estimatedTokens.input ?? tokensIn, tokensOut: nativeSession?.estimatedTokens.output ?? 0, toolCalls: 0,
            estimatedCostUSD: nativeSession.map { AIUsageTracker.estimateCostUSD(engine:engineName,model:modelName,tokensIn:$0.estimatedTokens.input,tokensOut:$0.estimatedTokens.output) } ?? 0, promptBreakdown: promptBreakdown, succeeded: false, error: errText
        )
        #if DEBUG
        var usageRecord = usageRecordBase
        usageRecord.reportedUsage = benchmarkUsage?.snapshot
        #else
        let usageRecord = usageRecordBase
        #endif
        AIUsageTracker.shared.record(usageRecord)
        let notice = AssistantProviderNotice.parse(errText)
        await AssistantProviderStatus.shared.record(selected, notice: notice)
        throw AIError.failed(notice.message)
    }

    private static func runRaw(_ prompt: String, engine: Engine?, timeout: TimeInterval = 90,
                               tier: ModelTier = .large, systemPrefix: String? = nil,
                               onToken: (@Sendable (String) -> Void)? = nil, nativeSession: AssistantNativeToolSession? = nil, requestEvidence: AssistantFixtureRequestEvidence? = nil) async throws -> String {
        let timeout = timeout.isFinite ? min(150, max(5, timeout)) : 90
        guard let e = engine ?? preferred else { throw AIError.noEngine }
        if e.isAPI {
            guard let keyID = e.apiKeyID, let key = Keychain.get(keyID), !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AIError.failed("Add an API key for \(e.title) in Settings → AI Assistant. The key is stored in macOS Keychain.")
            }
            return try await runAPI(prompt, engine: e, key: key, timeout: timeout, tier: tier, systemPrefix: systemPrefix, onToken: onToken, nativeSession: nativeSession, requestEvidence: requestEvidence)
        }
        let prompt = systemPrefix.map { $0 + "\n\n" + prompt } ?? prompt
        guard let exe = path(for: e) else { throw AIError.failed("\(e.title) is selected but is not installed or could not be found in PATH.") }
        #if DEBUG
        requestEvidence?.capture(prompt)
        #endif
        let childEnvironment = cliEnvironment(executable: exe)
        if e == .gemini {
            return try await GeminiACPClient.shared.runPrompt(
                prompt,
                model: e.model(for: tier),
                timeout: timeout,
                executable: exe,
                environment: childEnvironment,
                onToken: onToken
            )
        }
        return try await runCLI(prompt, engine: e, executable: exe, environment: childEnvironment, timeout: timeout, modelOverride: e.model(for: tier))
    }

    private final class CLIRequestState: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var continuation: CheckedContinuation<String, Error>?
        private var process: Process?
        private var terminationRequested = false

        func install(_ continuation: CheckedContinuation<String, Error>) -> Bool {
            lock.lock()
            if cancelled { lock.unlock(); continuation.resume(throwing: CancellationError()); return false }
            self.continuation = continuation
            lock.unlock()
            return true
        }
        func launch(_ child: Process) throws {
            lock.lock(); defer { lock.unlock() }
            guard !cancelled else { throw CancellationError() }
            try child.run()
            process = child
        }
        func finish(_ result: Result<String, Error>) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(with: result)
        }
        func terminate() {
            lock.lock()
            guard !terminationRequested else { lock.unlock(); return }
            terminationRequested = true
            let child = process
            if let child, child.isRunning { child.terminate() }
            lock.unlock()
            if let child {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                    if child.isRunning { _ = Darwin.kill(child.processIdentifier, SIGKILL) }
                }
            }
        }
        func cancel() {
            lock.lock()
            cancelled = true
            let pending = continuation
            continuation = nil
            lock.unlock()
            terminate()
            pending?.resume(throwing: CancellationError())
        }
    }

    private static func runCLI(_ prompt: String, engine e: Engine, executable exe: String,
                               environment childEnvironment: [String: String], timeout: TimeInterval, modelOverride: String? = nil) async throws -> String {
        let state = CLIRequestState()
        #if DEBUG
        let benchmarkUsage = CodexBenchmarkUsage.current
        #endif
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                guard state.install(cont) else { return }
                DispatchQueue.global(qos: .userInitiated).async {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: exe)
                    let finalMessageURL = e == .codex
                        ? FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-codex-\(UUID().uuidString).txt")
                        : nil
                    defer {
                        if let finalMessageURL { try? FileManager.default.removeItem(at: finalMessageURL) }
                    }
                    // Keep mail content out of process arguments for all CLI providers.
                    // Codex requires `-`; Claude reads a piped prompt without an argument.
                    p.arguments = e.arguments(e == .codex ? "-" : "", outputFile: finalMessageURL?.path, modelOverride: modelOverride)
                    #if DEBUG
                    if e == .codex, benchmarkUsage != nil { p.arguments?.append("--json") }
                    #endif
                    p.environment = childEnvironment
                    let out = Pipe(), err = Pipe()
                    p.standardOutput = out
                    p.standardError = err
                    let input = Pipe()
                    guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
                        state.finish(.failure(AIError.failed("Could not prepare the AI provider input pipe.")))
                        return
                    }
                    p.standardInput = input.fileHandleForReading
                    do { try state.launch(p) } catch { state.finish(.failure(error)); return }
                    // Only the child should retain the read end. Otherwise an
                    // early-exiting child leaves the parent writer blocked forever.
                    try? input.fileHandleForReading.close()
                    // Start draining both output pipes before writing stdin. A large
                    // mail context can otherwise fill stderr while Codex is still
                    // reading stdin, deadlocking the request before its timeout starts.
                    let output = DataBox(), stderr = DataBox(), timedOut = FlagBox(), inputFailed = FlagBox()
                    let drained = DispatchGroup()
                    drained.enter()
                    DispatchQueue.global(qos: .utility).async {
                        output.drain(out.fileHandleForReading, limit: 2 * 1024 * 1024)
                        drained.leave()
                    }
                    drained.enter()
                    DispatchQueue.global(qos: .utility).async {
                        stderr.drain(err.fileHandleForReading, limit: 256 * 1024)
                        drained.leave()
                    }
                    let limit = DispatchWorkItem {
                        timedOut.value = true
                        state.terminate()
                        state.finish(.failure(AIError.failed("AckAI timed out after \(Int(timeout)) seconds. Your message was not completed; try a shorter request or a faster model.")))
                    }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
                    let wroteInput = DispatchGroup()
                    wroteInput.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        defer { try? input.fileHandleForWriting.close(); wroteInput.leave() }
                        do { try input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8)) }
                        catch { inputFailed.value = true }
                    }
                    p.waitUntilExit()
                    drained.wait()
                    wroteInput.wait()
                    limit.cancel()
                    let errData = stderr.data
                    let stdout = String(decoding: output.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    #if DEBUG
                    if e == .codex, !output.exceeded { benchmarkUsage?.ingest(stdout) }
                    #endif
                    let fileSize = finalMessageURL.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
                    let oversizedFile = fileSize > 2 * 1024 * 1024
                    let finalMessage = oversizedFile ? nil : finalMessageURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    // Never fall back to Codex stdout: it may be a pretty-printed
                    // execution transcript containing the user's prompt.
                    let text = e == .codex ? (finalMessage ?? "") : stdout
                    if timedOut.value {
                        state.finish(.failure(AIError.failed("AckAI timed out after \(Int(timeout)) seconds. Your message was not completed; try a shorter request or a faster model.")))
                    } else if inputFailed.value {
                        state.finish(.failure(AIError.failed("Could not send the complete prompt to the AI provider.")))
                    } else if (e != .codex && output.exceeded) || oversizedFile {
                        state.finish(.failure(AIError.failed("The AI provider returned an oversized response.")))
                    } else if p.terminationStatus == 0, !text.isEmpty, !isRunTranscript(text) {
                        state.finish(.success(text))
                    } else {
                        let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                        if SummaryBudget.isContextFailure(msg) || SummaryBudget.isContextFailure(text) {
                            state.finish(.failure(AIError.failed("The model's context window is too small for this request.")))
                        } else if isRunTranscript(text) {
                            state.finish(.failure(AIError.failed("Codex returned run diagnostics instead of a final response. AckMail ignored it; please try again.")))
                        } else {
                            let fallback = e == .codex && msg.isEmpty ? "Codex did not write a final response. No mail action was performed; please try again." : "\(e.title) returned nothing."
                            state.finish(.failure(AIError.failed(msg.isEmpty ? fallback : AssistantProviderNotice.parse(msg + "\n" + stdout).message)))
                        }
                    }
                }
            }
        } onCancel: {
            state.cancel()
        }
    }

    static func cliTestRun(_ prompt: String, engine: Engine = .claude, executable: String, environment: [String: String], timeout: TimeInterval = 8) async throws -> String {
        try await runCLI(prompt, engine: engine, executable: executable, environment: environment, timeout: timeout)
    }

    /// Provider credentials must never be forwarded to a redirect target.
    private final class RejectAPIRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    /// Disposable HTTP fixture only; no Keychain lookup or real provider request.
    @MainActor static func nativeAPITestRun(_ prompt: String, system: String, engine: Engine, session: AssistantNativeToolSession, endpoint: URL) async throws -> String {
        guard AppModel.testingStoreDirectory != nil, endpoint.scheme == "http", endpoint.host == "127.0.0.1",
              let port = endpoint.port, (1024...65535).contains(port) else { throw AIError.failed("Native API fixture must be isolated and loopback-only.") }
        return try await runAPI(prompt,engine:engine,key:"fixture-only",timeout:10,systemPrefix:system,nativeSession:session,fixtureEndpoint:endpoint)
    }

    private static func runAPI(_ prompt: String, engine: Engine, key: String, timeout: TimeInterval,
                               tier: ModelTier = .large, systemPrefix: String? = nil,
                               onToken: (@Sendable (String) -> Void)? = nil, nativeSession: AssistantNativeToolSession? = nil, fixtureEndpoint: URL? = nil, requestEvidence: AssistantFixtureRequestEvidence? = nil) async throws -> String {
        guard let url = fixtureEndpoint ?? engine.endpointURL, let host = url.host else { throw AIError.failed("Invalid endpoint for \(engine.title).") }
        let model = engine.model(for: tier) ?? engine.model ?? ""
        guard !model.isEmpty else { throw AIError.failed("Enter a model ID for \(engine.title) in Settings → AI Assistant.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = min(150, timeout)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let wantsStream = nativeSession == nil && onToken != nil && (engine == .anthropicAPI || engine == .openAIAPI)
        var payload: [String: Any]
        switch engine {
        case .openAIAPI:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            if let systemPrefix, !systemPrefix.isEmpty {
                payload = ["model": model, "instructions": systemPrefix, "input": prompt]
            } else {
                payload = ["model": model, "input": prompt]
            }
            if wantsStream { payload["stream"] = true }
        case .anthropicAPI:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var body: [String: Any] = ["model": model, "max_tokens": 4096, "messages": [["role": "user", "content": prompt]]]
            if let systemPrefix, !systemPrefix.isEmpty {
                body["system"] = [["type": "text", "text": systemPrefix, "cache_control": ["type": "ephemeral"]]]
            }
            if wantsStream { body["stream"] = true }
            payload = body
        case .geminiAPI:
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            let combined = systemPrefix.map { $0 + "\n\n" + prompt } ?? prompt
            payload = ["contents": [["role": "user", "parts": [["text": combined]]]]]
        default: throw AIError.failed("\(engine.title) is not an API provider.")
        }
        if let nativeSession {
            let expected: AssistantNativeToolProtocol.Provider = engine == .openAIAPI ? .openAI : engine == .anthropicAPI ? .anthropic : .gemini
            guard nativeSession.provider == expected else { throw AIError.failed("Native tool session/provider mismatch.") }
            payload = try nativeSession.payload(prompt:prompt,system:systemPrefix,model:model)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        #if DEBUG
        if let data = request.httpBody { requestEvidence?.capture(String(decoding:data,as:UTF8.self)) }
        #endif
        let auditID = ConnectionAudit.begin(host: host, port: 443, purpose: "AckAI · \(engine.title)")
        let started = Date()
        do {
            if wantsStream, let onToken {
                var full = BoundedTextOutput()
                let (_, response) = try await BoundedHTTPTransfer.read(request, timeout: timeout) { data in
                    guard let line = String(data: data, encoding: .utf8), line.hasPrefix("data:") else { return true }
                    let jsonStr = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if jsonStr == "[DONE]" { return false }
                    guard let jsonData = jsonStr.data(using: .utf8),
                          let obj = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] else { return true }
                    var delta: String?
                    if engine == .anthropicAPI,
                       let d = obj["delta"] as? [String: Any],
                       let t = d["text"] as? String {
                        delta = t
                    } else if engine == .openAIAPI {
                        if let t = obj["delta"] as? String { delta = t }
                        else if let choices = obj["choices"] as? [[String: Any]],
                                let d = choices.first?["delta"] as? [String: Any],
                                let t = d["content"] as? String { delta = t }
                    }
                    if let delta, !delta.isEmpty {
                        try full.append(delta)
                        onToken(delta)
                    }
                    return true
                }
                let http = response as? HTTPURLResponse
                guard (200..<300).contains(http?.statusCode ?? 0) else {
                    throw AIError.failed("\(engine.title) streaming returned HTTP \(http?.statusCode ?? 0).")
                }
                ConnectionAudit.finish(auditID, succeeded: true, duration: Date().timeIntervalSince(started))
                let trimmed = full.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw AIError.failed("\(engine.title) returned an empty stream.") }
                return trimmed
            }
            let (data, response) = try await BoundedHTTPTransfer.read(request, timeout: timeout)
            let http = response as? HTTPURLResponse
            let success = (200..<300).contains(http?.statusCode ?? 0)
            ConnectionAudit.finish(auditID, succeeded: success, duration: Date().timeIntervalSince(started))
            guard success else {
                let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                let error = object?["error"] as? [String: Any]
                let message = (error?["message"] as? String) ?? (error?["status"] as? String) ?? "HTTP \(http?.statusCode ?? 0)"
                throw AIError.failed(AssistantProviderNotice.parse("HTTP \(http?.statusCode ?? 0): " + message + (http?.value(forHTTPHeaderField: "Retry-After").map { "\nRetry after " + $0 + " seconds" } ?? "")).message)
            }
            if let nativeSession {
                do { return try nativeSession.accept(data) }
                catch { throw AIError.failed("Native tool response was invalid or incomplete. No calls from that response were executed. Check earlier tool results before retrying.") }
            }
            guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw AIError.failed("\(engine.title) returned an unreadable response.")
            }
            let output: String
            switch engine {
            case .openAIAPI:
                let items = object["output"] as? [[String: Any]] ?? []
                output = items.flatMap { $0["content"] as? [[String: Any]] ?? [] }
                    .filter { ($0["type"] as? String) == "output_text" }
                    .compactMap { $0["text"] as? String }.joined(separator: "\n")
            case .anthropicAPI:
                output = (object["content"] as? [[String: Any]] ?? [])
                    .filter { ($0["type"] as? String) == "text" }
                    .compactMap { $0["text"] as? String }.joined(separator: "\n")
            case .geminiAPI:
                let candidates = object["candidates"] as? [[String: Any]] ?? []
                output = candidates.first?["content"].flatMap { $0 as? [String: Any] }?["parts"].flatMap { $0 as? [[String: Any]] }?
                    .compactMap { $0["text"] as? String }.joined(separator: "\n") ?? ""
            default: output = ""
            }
            guard output.utf8.count <= 1024 * 1024 else { throw HTTPTransferError.outputTooLarge }
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw AIError.failed("\(engine.title) returned no text. Check the selected model and key permissions.") }
            return trimmed
        } catch {
            if !(error is AIError) { ConnectionAudit.finish(auditID, succeeded: false, duration: Date().timeIntervalSince(started)) }
            throw error
        }
    }

    static func phase2SelfTest() throws {
        guard Engine.anthropicAPI.model(for: .small) == "claude-3-5-haiku-latest",
              Engine.openAIAPI.model(for: .small) == "gpt-4o-mini",
              Engine.geminiAPI.model(for: .small) == "gemini-2.5-flash",
              Engine.claude.isCLI, Engine.codex.isCLI, Engine.gemini.isCLI,
              !Engine.anthropicAPI.isCLI,
              isTransientError("HTTP 429 rate limit exceeded"),
              isTransientError("The request timed out"),
              !isTransientError("Invalid API key") else {
            throw AIError.failed("Phase 2 engine tier / transient retry checks failed")
        }
        let source = URL(string: "https://api.example.test")!
        let target = URLRequest(url: URL(string: "https://other.example.test")!)
        let response = HTTPURLResponse(url: source, statusCode: 302, httpVersion: nil, headerFields: nil)!
        var redirected: URLRequest? = target
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: source)
        RejectAPIRedirects().urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: target) { redirected = $0 }
        session.invalidateAndCancel()
        guard redirected == nil else { throw AIError.failed("AI provider redirects must be rejected") }
        print("Phase 2 engine tiers, streaming, retry and redirect checks OK")
    }
}
