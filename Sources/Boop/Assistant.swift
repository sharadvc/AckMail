import Foundation

/// Runs the user's own AI command-line tools (Claude Code, Codex, Gemini CLI) for drafting and summarising.
/// The tool only sees the text Boop passes it. It never sends or moves mail.
enum Assistant {
    enum Engine: String, CaseIterable, Identifiable {
        case claude, codex, gemini, ollama
        case openAIAPI, anthropicAPI, geminiAPI
        var id: String { rawValue }
        var title: String {
            switch self {
            case .claude: return "Claude Code"
            case .codex: return "Codex"
            case .gemini: return "Gemini CLI"
            case .ollama: return "Ollama · Local"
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
            case .ollama: return "cpu"
            case .openAIAPI: return "sparkle"
            case .anthropicAPI: return "text.bubble"
            case .geminiAPI: return "diamond"
            }
        }
        var isAPI: Bool { [.openAIAPI, .anthropicAPI, .geminiAPI].contains(self) }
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
                let model = (self.model ?? "gemini-3.8-flash").addingPercentEncoding(withAllowedCharacters: allowedModelCharacters) ?? "gemini-3.8-flash"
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
            case .openAIAPI: return "gpt-6-astra"
            case .anthropicAPI: return "claude-sonnet-5-5"
            case .geminiAPI: return "gemini-3.8-flash"
            default: return nil
            }
        }
        func arguments(_ prompt: String, outputFile: String? = nil) -> [String] {
            let m = model.map { [$0] } ?? []
            switch self {
            // Boop runs its own tool loop, so the CLI needs no tools, MCP servers, plugins or saved sessions.
            // That cuts a few seconds of start-up per call. --bare is not used because it drops login.
            case .claude:
                return (m.isEmpty ? [] : ["--model"] + m)
                    + ["--tools", "", "--no-session-persistence", "--disable-slash-commands", "--strict-mcp-config", "--effort", "low", "-p", prompt]
            case .codex:
                let effort = UserDefaults.standard.string(forKey: "codexEffort") ?? ""
                let validEfforts = ["minimal", "low", "medium", "high", "xhigh", "max", "ultra"]
                let config = validEfforts.contains(effort) ? ["-c", "model_reasoning_effort=\(effort)"] : []
                let output = outputFile.map { ["--output-last-message", $0] } ?? []
                return ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only", "-C", NSTemporaryDirectory()] + config + (m.isEmpty ? [] : ["-m"] + m) + output + [prompt]
            case .gemini: return (m.isEmpty ? [] : ["-m"] + m) + ["-p", prompt]
            case .ollama:
                guard let selected = model, !selected.isEmpty else { return ["list"] }
                return ["run", "--nowordwrap", selected, prompt]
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

    private final class DataBox { var data = Data() }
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
        return executablePath(named: e.rawValue, directories: dirs)
    }

    static var installed: [Engine] { Engine.allCases.filter { !$0.isAPI && path(for: $0) != nil } }
    static var selectable: [Engine] { installed + Engine.allCases.filter(\.isAPI) }
    static var configured: [Engine] { installed + Engine.allCases.filter { $0.apiKeyID.map { Keychain.get($0) != nil } ?? false } }
    static var preferred: Engine? {
        installed.first ?? Engine.allCases.first { engine in
            engine.isAPI && (engine.apiKeyID.flatMap(Keychain.get)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        }
    }
    static func canRun(_ engine: Engine?) -> Bool {
        guard let engine else { return preferred != nil }
        if engine.isAPI { return engine.apiKeyID.map { Keychain.get($0) != nil } ?? false }
        return path(for: engine) != nil
    }

    /// Prefer the CLI's model discovery when supported. Older releases only
    /// document example models, so expose those as examples, not entitlements.
    static func discoverGeminiModels() async -> (models: [String], note: String) {
        guard let executable = path(for: .gemini) else { return ([], "Gemini CLI is not installed.") }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                func run(_ arguments: [String]) -> String? {
                    let process = Process(); process.executableURL = URL(fileURLWithPath: executable)
                    process.arguments = arguments
                    process.environment = cliEnvironment(executable: executable)
                    let output = Pipe(); process.standardOutput = output
                    process.standardError = FileHandle.nullDevice; process.standardInput = FileHandle.nullDevice
                    do { try process.run() } catch { return nil }
                    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timeout)
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit(); timeout.cancel()
                    guard process.terminationStatus == 0 else { return nil }
                    return String(data: data, encoding: .utf8)
                }
                func names(_ text: String) -> [String] {
                    guard let regex = try? NSRegularExpression(pattern: #"\bgemini-[0-9]+(?:\.[0-9]+)?-[a-z0-9]+(?:-[a-z0-9]+)*\b"#, options: [.caseInsensitive]) else { return [] }
                    let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
                    return Array(Set(matches)).sorted()
                }
                let help = run(["--help"]) ?? ""
                let arguments: [String]? = help.contains("--list-models") ? ["--list-models"] : (help.contains("gemini models") ? ["models"] : nil)
                if let arguments, let output = run(arguments) {
                    let found = names(output)
                    if !found.isEmpty { continuation.resume(returning: (found, "Discovered by Gemini CLI; access depends on your sign-in.")); return }
                }
                let docs = URL(fileURLWithPath: executable).resolvingSymlinksInPath().deletingLastPathComponent()
                    .appendingPathComponent("docs/cli/model.md")
                var examples = Set((try? String(contentsOf: docs, encoding: .utf8)).map(names) ?? [])
                // Older bundled CLI builds contain their own model constants in
                // generated chunks. Inspect only the model config section; these
                // names are not a claim that this account has access to them.
                let bundle = URL(fileURLWithPath: executable).resolvingSymlinksInPath().deletingLastPathComponent()
                if let files = try? FileManager.default.contentsOfDirectory(at: bundle, includingPropertiesForKeys: nil) {
                    for file in files where file.lastPathComponent.hasPrefix("chunk-") && file.pathExtension == "js" {
                        guard let text = try? String(contentsOf: file, encoding: .utf8),
                              let start = text.range(of: "// packages/core/dist/src/config/models.js") else { continue }
                        let section = String(text[start.lowerBound...].prefix(6000))
                        for line in section.components(separatedBy: .newlines)
                            where line.hasPrefix("var ") && line.contains("GEMINI") && !line.contains("EMBEDDING") {
                            examples.formUnion(names(line))
                        }
                        break
                    }
                }
                continuation.resume(returning: (examples.sorted(), "Your Gemini CLI does not expose account model discovery. These IDs come from its bundled catalog; availability depends on your sign-in. You can also enter an ID below."))
            }
        }
    }

    /// Ollama exposes the installed local model list without downloading models.
    static func discoverOllamaModels() async -> [String] {
        guard let executable = path(for: .ollama) else { return [] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = ["list"]
                process.environment = cliEnvironment(executable: executable)
                let output = Pipe()
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    timeout.cancel()
                    guard process.terminationStatus == 0 else { continuation.resume(returning: []); return }
                    let models = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).dropFirst()
                        .compactMap { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) }
                    continuation.resume(returning: models)
                } catch { continuation.resume(returning: []) }
            }
        }
    }

    /// Runs one prompt through the chosen engine (or the first installed one) and returns its text output.
    /// All model calls flow through this entry point for unified telemetry, token/cost tracking, and budget enforcement.
    static func run(_ prompt: String, engine: Engine?, timeout: TimeInterval = 180,
                    purpose: String = "chat", isBackground: Bool = false,
                    promptBreakdown: PromptSectionBreakdown? = nil) async throws -> String {
        if case .exceeded(let spent, let cap) = AIUsageTracker.shared.checkBudget() {
            throw AIError.failed("Daily AI usage cap reached ($\(String(format: "%.2f", spent)) / $\(String(format: "%.2f", cap))). Raise the cap in Settings → AI Assistant to continue.")
        }
        if isBackground && !AIUsageTracker.shared.canRunBackgroundCall() {
            throw AIError.failed("Daily background AI call cap reached.")
        }
        let selected = engine ?? preferred
        let engineName = selected?.rawValue ?? "none"
        let modelName = selected?.model ?? "default"
        let start = CFAbsoluteTimeGetCurrent()
        let signpost = PerfTelemetry.shared.beginInterval("AICall")
        let tokensIn = AIUsageTracker.estimateTokens(prompt)
        do {
            let result = try await runRaw(prompt, engine: engine, timeout: timeout)
            if AssistantProviderNotice.isFailureResponse(result) { throw AIError.failed(result) }
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
            PerfTelemetry.shared.endInterval("AICall", signpost)
            let tokensOut = AIUsageTracker.estimateTokens(result)
            let toolCalls = result.components(separatedBy: "<tool ").count - 1
            let cost = AIUsageTracker.estimateCostUSD(engine: engineName, model: modelName, tokensIn: tokensIn, tokensOut: tokensOut)
            AIUsageTracker.shared.record(AICallRecord(
                id: UUID(), timestamp: Date(), engine: engineName, model: modelName,
                purpose: purpose, isBackground: isBackground, ttftMs: elapsedMs, totalMs: elapsedMs,
                tokensIn: tokensIn, tokensOut: tokensOut, toolCalls: max(0, toolCalls),
                estimatedCostUSD: cost, promptBreakdown: promptBreakdown, succeeded: true, error: nil
            ))
            if let selected { await AssistantProviderStatus.shared.record(selected, notice: nil) }
            return result
        } catch {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
            PerfTelemetry.shared.endInterval("AICall", signpost)
            AIUsageTracker.shared.record(AICallRecord(
                id: UUID(), timestamp: Date(), engine: engineName, model: modelName,
                purpose: purpose, isBackground: isBackground, ttftMs: elapsedMs, totalMs: elapsedMs,
                tokensIn: tokensIn, tokensOut: 0, toolCalls: 0,
                estimatedCostUSD: 0, promptBreakdown: promptBreakdown, succeeded: false, error: error.localizedDescription
            ))
            let notice = AssistantProviderNotice.parse(error.localizedDescription)
            if let selected { await AssistantProviderStatus.shared.record(selected, notice: notice) }
            throw AIError.failed(notice.message)
        }
    }

    private static func runRaw(_ prompt: String, engine: Engine?, timeout: TimeInterval = 180) async throws -> String {
        let timeout = timeout.isFinite ? min(180, max(5, timeout)) : 180
        guard let e = engine ?? preferred else { throw AIError.noEngine }
        if e.isAPI {
            guard let keyID = e.apiKeyID, let key = Keychain.get(keyID), !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AIError.failed("Add an API key for \(e.title) in Settings → AI Assistant. The key is stored in macOS Keychain.")
            }
            return try await runAPI(prompt, engine: e, key: key, timeout: timeout)
        }
        guard let exe = path(for: e) else { throw AIError.failed("\(e.title) is selected but is not installed or could not be found in PATH.") }
        if e == .ollama, (e.model ?? "").isEmpty {
            throw AIError.failed("Choose an installed Ollama model in the assistant model picker first.")
        }
        let childEnvironment = cliEnvironment(executable: exe)
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                let finalMessageURL = e == .codex
                    ? FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-codex-\(UUID().uuidString).txt")
                    : nil
                defer {
                    if let finalMessageURL { try? FileManager.default.removeItem(at: finalMessageURL) }
                }
                // Codex appends stdin as a second prompt whenever a prompt argument is also present.
                // Give it the prompt through its documented `-` input mode so the empty GUI stdin
                // cannot leak a diagnostic block into the assistant's answer.
                p.arguments = e.arguments(e == .codex ? "-" : prompt, outputFile: finalMessageURL?.path)
                p.environment = childEnvironment
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                let input = e == .codex ? Pipe() : nil
                p.standardInput = input?.fileHandleForReading ?? FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(throwing: error); return }
                // Start draining both output pipes before writing stdin. A large
                // mail context can otherwise fill stderr while Codex is still
                // reading stdin, deadlocking the request before its timeout starts.
                let output = DataBox(), stderr = DataBox(), timedOut = FlagBox()
                let drained = DispatchGroup()
                drained.enter()
                DispatchQueue.global(qos: .utility).async {
                    output.data = out.fileHandleForReading.readDataToEndOfFile()
                    drained.leave()
                }
                drained.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderr.data = err.fileHandleForReading.readDataToEndOfFile()
                    drained.leave()
                }
                let limit = DispatchWorkItem {
                    guard p.isRunning else { return }
                    timedOut.value = true
                    p.terminate()
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
                let wroteInput = DispatchGroup()
                if let input {
                    wroteInput.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        defer { try? input.fileHandleForWriting.close(); wroteInput.leave() }
                        try? input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
                    }
                }
                p.waitUntilExit()
                drained.wait()
                wroteInput.wait()
                limit.cancel()
                let errData = stderr.data
                let stdout = String(decoding: output.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let finalMessage = finalMessageURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                // Never fall back to Codex stdout: it may be a pretty-printed
                // execution transcript containing the user's prompt.
                let text = e == .codex ? (finalMessage ?? "") : stdout
                if timedOut.value {
                    cont.resume(throwing: AIError.failed("AckAI timed out after \(Int(timeout)) seconds. Your message was not completed; try a shorter request or a faster model."))
                } else if p.terminationStatus == 0, !text.isEmpty, !isRunTranscript(text) {
                    cont.resume(returning: text)
                } else {
                    let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    if SummaryBudget.isContextFailure(msg) || SummaryBudget.isContextFailure(text) {
                        cont.resume(throwing: AIError.failed("The model's context window is too small for this request."))
                    } else if isRunTranscript(text) {
                        cont.resume(throwing: AIError.failed("Codex returned run diagnostics instead of a final response. AckMail ignored it; please try again."))
                    } else {
                        let fallback = e == .codex && msg.isEmpty ? "Codex did not write a final response. No mail action was performed; please try again." : "\(e.title) returned nothing."
                        cont.resume(throwing: AIError.failed(msg.isEmpty ? fallback : AssistantProviderNotice.parse(msg + "\n" + stdout).message))
                    }
                }
            }
        }
    }

    private static func runAPI(_ prompt: String, engine: Engine, key: String, timeout: TimeInterval) async throws -> String {
        guard let url = engine.endpointURL, let host = engine.endpointHost else { throw AIError.failed("Invalid endpoint for \(engine.title).") }
        let model = engine.model ?? ""
        guard !model.isEmpty else { throw AIError.failed("Enter a model ID for \(engine.title) in Settings → AI Assistant.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = min(150, timeout)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any]
        switch engine {
        case .openAIAPI:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            payload = ["model": model, "input": prompt]
        case .anthropicAPI:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            payload = ["model": model, "max_tokens": 4096, "messages": [["role": "user", "content": prompt]]]
        case .geminiAPI:
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            payload = ["contents": [["role": "user", "parts": [["text": prompt]]]]]
        default: throw AIError.failed("\(engine.title) is not an API provider.")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let auditID = ConnectionAudit.begin(host: host, port: 443, purpose: "AckAI · \(engine.title)")
        let started = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            let success = (200..<300).contains(http?.statusCode ?? 0)
            ConnectionAudit.finish(auditID, succeeded: success, duration: Date().timeIntervalSince(started))
            guard success else {
                let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                let error = object?["error"] as? [String: Any]
                let message = (error?["message"] as? String) ?? (error?["status"] as? String) ?? "HTTP \(http?.statusCode ?? 0)"
                throw AIError.failed(AssistantProviderNotice.parse("HTTP \(http?.statusCode ?? 0): " + message + (http?.value(forHTTPHeaderField: "Retry-After").map { "\nRetry after " + $0 + " seconds" } ?? "")).message)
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
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw AIError.failed("\(engine.title) returned no text. Check the selected model and key permissions.") }
            return trimmed
        } catch {
            if !(error is AIError) { ConnectionAudit.finish(auditID, succeeded: false, duration: Date().timeIntervalSince(started)) }
            throw error
        }
    }
}
