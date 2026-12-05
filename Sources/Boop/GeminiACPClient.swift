import AppKit
import Foundation

/// Persistent JSON-RPC 2.0 Agent Client Protocol (ACP) client for Gemini (`agy acp` or `gemini --acp`).
/// Keeps one warm ACP subprocess alive across requests, opens an isolated session per prompt,
/// streams `agent_message_chunk` tokens in real time, and discovers live models via `session/new`.
final class GeminiACPClient: @unchecked Sendable {
    static let shared = GeminiACPClient()

    private let queue = DispatchQueue(label: "com.sharad.boop.gemini-acp", qos: .userInitiated)
    private var process: Process?
    private let processLock = NSLock()
    private var activeRequest: RequestState?
    private var executablePath: String?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var readBuffer = Data()
    private var nextID: Int = 1
    private var terminationObserver: NSObjectProtocol?

    private final class RequestState: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var continuation: CheckedContinuation<String, Error>?

        var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }
            return cancelled
        }
        func install(_ continuation: CheckedContinuation<String, Error>) -> Bool {
            lock.lock()
            if cancelled {
                lock.unlock()
                continuation.resume(throwing: CancellationError())
                return false
            }
            self.continuation = continuation
            lock.unlock()
            return true
        }
        func cancel() {
            lock.lock()
            cancelled = true
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(throwing: CancellationError())
        }
        func finish(_ result: Result<String, Error>) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(with: result)
        }
    }

    private init() {
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.shutdown()
        }
    }

    func shutdown() {
        // The serial queue may be waiting on a long-running prompt. Never
        // block the app's termination notification while waiting for it.
        processLock.lock()
        if let child = process, child.isRunning { child.terminate() }
        processLock.unlock()
    }

    static func launchArguments(for executable: String) -> [String] {
        let name = URL(fileURLWithPath: executable).lastPathComponent.lowercased()
        return name == "agy" ? ["acp"] : ["--acp"]
    }

    func discoverModels(executable: String, environment: [String: String]) async -> (models: [String], note: String) {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                do {
                    try ensureConnected(executable: executable, environment: environment, timeout: 15)
                    let sessionResp = try sendRequest(
                        method: "session/new",
                        params: ["cwd": NSTemporaryDirectory(), "mcpServers": []],
                        timeout: 15
                    )
                    if let result = sessionResp["result"] as? [String: Any] {
                        let sessionID = result["sessionId"] as? String
                        let modelsObj = result["models"] as? [String: Any]
                        let available = modelsObj?["availableModels"] as? [[String: Any]] ?? []
                        let ids = available.compactMap { $0["modelId"] as? String }.filter { !$0.isEmpty }
                        if let sessionID {
                            sendNotificationOrIgnore(method: "session/close", params: ["sessionId": sessionID])
                        }
                        if !ids.isEmpty {
                            cont.resume(returning: (ids, "Discovered live via Gemini ACP."))
                            return
                        }
                    }
                    if let err = (sessionResp["error"] as? [String: Any])?["message"] as? String, !err.isEmpty {
                        cont.resume(returning: ([], "Gemini ACP: \(err)"))
                        return
                    }
                    cont.resume(returning: ([], "Connected to Gemini ACP; using its default model."))
                } catch {
                    resetProcess()
                    cont.resume(returning: ([], "Gemini ACP unavailable: \(error.localizedDescription)"))
                }
            }
        }
    }

    func runPrompt(
        _ prompt: String,
        model: String?,
        timeout: TimeInterval,
        executable: String,
        environment: [String: String],
        onToken: (@Sendable (String) -> Void)?
    ) async throws -> String {
        let request = RequestState()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                guard request.install(cont) else { return }
                queue.async { [self] in
                    guard !request.isCancelled else { request.finish(.failure(CancellationError())); return }
                    processLock.lock()
                    activeRequest = request
                    processLock.unlock()
                    defer {
                        processLock.lock()
                        if activeRequest === request { activeRequest = nil }
                        processLock.unlock()
                    }
                    do {
                        guard !request.isCancelled else { throw CancellationError() }
                        let result = try runPromptSync(
                            prompt, model: model, timeout: timeout, executable: executable,
                            environment: environment, onToken: onToken, request: request
                        )
                        guard !request.isCancelled else { throw CancellationError() }
                        request.finish(.success(result))
                    } catch {
                        if request.isCancelled { resetProcess(); request.finish(.failure(CancellationError())) }
                        else { request.finish(.failure(error)) }
                    }
                }
            }
        } onCancel: { [self] in
            request.cancel()
            processLock.lock()
            if activeRequest === request, let child = process, child.isRunning { child.terminate() }
            processLock.unlock()
        }
    }

    private func runPromptSync(
        _ prompt: String,
        model: String?,
        timeout: TimeInterval,
        executable: String,
        environment: [String: String],
        onToken: (@Sendable (String) -> Void)?,
        request: RequestState
    ) throws -> String {
        guard !request.isCancelled else { throw CancellationError() }
        let deadline = Date().addingTimeInterval(timeout)
        try ensureConnected(executable: executable, environment: environment, timeout: min(20, timeout), request: request)
        guard !request.isCancelled else { throw CancellationError() }

        let newSessionResp = try sendRequest(
            method: "session/new",
            params: ["cwd": NSTemporaryDirectory(), "mcpServers": []],
            timeout: max(5, deadline.timeIntervalSinceNow)
        )
        if let err = newSessionResp["error"] as? [String: Any] {
            let msg = (err["message"] as? String) ?? "Failed to create Gemini ACP session."
            throw Assistant.AIError.failed(msg)
        }
        guard let result = newSessionResp["result"] as? [String: Any],
              let sessionID = result["sessionId"] as? String, !sessionID.isEmpty else {
            throw Assistant.AIError.failed("Gemini ACP did not return a session ID.")
        }
        defer {
            if process?.isRunning == true {
                sendNotificationOrIgnore(method: "session/close", params: ["sessionId": sessionID])
            }
        }

        if let model = model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
            let modelResponse = try sendRequest(
                method: "session/set_model",
                params: ["sessionId": sessionID, "modelId": model],
                timeout: max(5, min(10, deadline.timeIntervalSinceNow))
            )
            if let error = modelResponse["error"] as? [String: Any] {
                let message = error["message"] as? String ?? "The provider rejected the selected model."
                throw Assistant.AIError.failed("Could not select Gemini model: \(message)")
            }
        }

        guard !request.isCancelled else { throw CancellationError() }
        let reqID = allocateID()
        try writeMessage([
            "jsonrpc": "2.0",
            "id": reqID,
            "method": "session/prompt",
            "params": [
                "sessionId": sessionID,
                "prompt": [["type": "text", "text": prompt]]
            ]
        ])

        var fullText = ""
        var responseBytes = 0
        let maxResponseBytes = 2 * 1024 * 1024
        while true {
            guard !request.isCancelled else { throw CancellationError() }
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else {
                resetProcess()
                throw Assistant.AIError.failed("AckAI timed out after \(Int(timeout)) seconds. Your message was not completed; try a shorter request or a faster model.")
            }
            guard let msg = try readMessage(timeout: remaining) else {
                resetProcess()
                throw Assistant.AIError.failed("Gemini ACP connection closed unexpectedly.")
            }

            // Handle incoming server-to-client permission requests by cancelling them:
            // AckMail manages its own read-only mail tools and must not grant local shell/file access.
            if let method = msg["method"] as? String, let incomingID = msg["id"] {
                if method == "session/request_permission" {
                    try? writeMessage([
                        "jsonrpc": "2.0",
                        "id": incomingID,
                        "result": ["outcome": ["outcome": "cancelled"]]
                    ])
                } else {
                    try? writeMessage([
                        "jsonrpc": "2.0",
                        "id": incomingID,
                        "error": ["code": -32601, "message": "Unsupported client method"]
                    ])
                }
                continue
            }

            if (msg["method"] as? String) == "session/update",
               let params = msg["params"] as? [String: Any],
               (params["sessionId"] as? String) == sessionID,
               let update = params["update"] as? [String: Any],
               (update["sessionUpdate"] as? String) == "agent_message_chunk",
               let content = update["content"] as? [String: Any],
               (content["type"] as? String) == "text",
               let text = content["text"] as? String, !text.isEmpty {
                let chunkBytes = text.utf8.count
                guard chunkBytes <= maxResponseBytes - responseBytes else {
                    resetProcess()
                    throw Assistant.AIError.failed("Gemini ACP returned an oversized response.")
                }
                responseBytes += chunkBytes
                fullText += text
                if !request.isCancelled { onToken?(text) }
                continue
            }

            if let id = msg["id"] as? Int, id == reqID {
                if let err = msg["error"] as? [String: Any] {
                    let errMsg = (err["message"] as? String) ?? "Gemini ACP request failed."
                    throw Assistant.AIError.failed(errMsg)
                }
                let trimmed = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    throw Assistant.AIError.failed("Gemini ACP returned an empty response.")
                }
                return trimmed
            }
        }
    }

    // MARK: - Process & JSON-RPC transport

    private func ensureConnected(executable: String, environment: [String: String], timeout: TimeInterval, request: RequestState? = nil) throws {
        guard request?.isCancelled != true else { throw CancellationError() }
        if let p = process, p.isRunning, executablePath == executable, stdinHandle != nil, stdoutHandle != nil {
            return
        }
        resetProcess()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = Self.launchArguments(for: executable)
        p.environment = environment
        let inPipe = Pipe()
        let outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        try p.run()

        processLock.lock()
        self.process = p
        let cancelled = request?.isCancelled == true
        if cancelled, p.isRunning { p.terminate() }
        processLock.unlock()
        if cancelled { resetProcess(); throw CancellationError() }
        self.executablePath = executable
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outPipe.fileHandleForReading
        self.readBuffer.removeAll(keepingCapacity: true)
        self.nextID = 1

        let initResp = try sendRequest(
            method: "initialize",
            params: [
                "protocolVersion": 1,
                "clientCapabilities": [:],
                "clientInfo": ["name": "AckMail", "version": "0.1"]
            ],
            timeout: timeout
        )
        if let err = initResp["error"] as? [String: Any] {
            let msg = (err["message"] as? String) ?? "Gemini ACP initialization failed."
            resetProcess()
            throw Assistant.AIError.failed(msg)
        }
    }

    private func resetProcess() {
        try? stdinHandle?.close()
        try? stdoutHandle?.close()
        processLock.lock()
        if let p = process, p.isRunning { p.terminate() }
        process = nil
        processLock.unlock()
        executablePath = nil
        stdinHandle = nil
        stdoutHandle = nil
        readBuffer.removeAll(keepingCapacity: false)
    }

    private func allocateID() -> Int {
        let id = nextID
        nextID += 1
        return id
    }

    private func sendNotificationOrIgnore(method: String, params: [String: Any]) {
        let reqID = allocateID()
        try? writeMessage(["jsonrpc": "2.0", "id": reqID, "method": method, "params": params])
    }

    private func sendRequest(method: String, params: [String: Any], timeout: TimeInterval) throws -> [String: Any] {
        let reqID = allocateID()
        try writeMessage(["jsonrpc": "2.0", "id": reqID, "method": method, "params": params])
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else {
                resetProcess()
                throw Assistant.AIError.failed("Gemini ACP timed out waiting for \(method).")
            }
            guard let msg = try readMessage(timeout: remaining) else {
                resetProcess()
                throw Assistant.AIError.failed("Gemini ACP closed while waiting for \(method).")
            }
            if let id = msg["id"] as? Int, id == reqID {
                return msg
            }
        }
    }

    private func writeMessage(_ obj: [String: Any]) throws {
        guard let stdinHandle else { throw Assistant.AIError.failed("Gemini ACP stdin is closed.") }
        var data = try JSONSerialization.data(withJSONObject: obj)
        data.append(0x0A) // '\n'
        try stdinHandle.write(contentsOf: data)
    }

    private func readMessage(timeout: TimeInterval) throws -> [String: Any]? {
        guard let stdoutHandle else { return nil }
        let fd = stdoutHandle.fileDescriptor
        let deadline = Date().addingTimeInterval(timeout)
        var tmp = [UInt8](repeating: 0, count: 16384)

        while true {
            if let newlineIdx = readBuffer.firstIndex(of: 0x0A) {
                let lineData = readBuffer.subdata(in: 0..<newlineIdx)
                readBuffer.removeSubrange(0...newlineIdx)
                if lineData.isEmpty { continue }
                if let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any] {
                    return obj
                }
                // Skip any non-JSON banner lines emitted on stdout
                continue
            }

            let remainingMs = Int32(max(1, min(Int(deadline.timeIntervalSinceNow * 1000), 60_000)))
            if deadline.timeIntervalSinceNow <= 0 { return nil }

            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, remainingMs)
            if ready == 0 {
                if deadline.timeIntervalSinceNow <= 0 { return nil }
                continue
            }
            if ready < 0 {
                if errno == EINTR { continue }
                return nil
            }
            let n = tmp.withUnsafeMutableBytes { ptr in
                guard let address = ptr.baseAddress, !ptr.isEmpty else { return -1 }
                return Darwin.read(fd, address, ptr.count)
            }
            if n <= 0 { return nil }
            readBuffer.append(tmp, count: n)
            guard readBuffer.count <= 8 * 1024 * 1024 else {
                resetProcess()
                throw Assistant.AIError.failed("Gemini ACP returned an oversized message.")
            }
        }
    }
}
