import Foundation

enum HTTPTransferError: Error, LocalizedError {
    case responseTooLarge, lineTooLarge, outputTooLarge
    var errorDescription: String? {
        switch self {
        case .responseTooLarge: return "The provider response exceeded the safe size limit."
        case .lineTooLarge: return "The provider stream contained an oversized event."
        case .outputTooLarge: return "The provider output exceeded the safe size limit."
        }
    }
}

struct BoundedTextOutput {
    private(set) var text = ""
    private var bytes = 0
    let maximumBytes: Int
    init(maximumBytes: Int = 1024 * 1024) { self.maximumBytes = maximumBytes }
    mutating func append(_ value: String) throws {
        let incoming = value.utf8.count
        guard incoming <= maximumBytes - bytes else { throw HTTPTransferError.outputTooLarge }
        bytes += incoming
        text += value
    }
}

/// One disposable session per turn: resource timeout is a total deadline, unlike
/// request timeout, which a trickling peer can keep resetting. Byte-wise parsing
/// bounds events before turning them into Strings. Redirects never carry secrets.
enum BoundedHTTPTransfer {
    // Process data delegate callbacks directly. AsyncBytes can defer small chunks
    // on older Foundation versions, hiding a completion event until timeout.
    private final class Transfer: NSObject, URLSessionDataDelegate {
        let queue: OperationQueue = {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            return queue
        }()
        let maximumBytes: Int
        let maximumLineBytes: Int
        let onLine: ((Data) throws -> Bool)?
        var continuation: CheckedContinuation<(Data, URLResponse), Error>?
        var session: URLSession?
        var response: URLResponse?
        var data = Data()
        var count = 0
        var streaming = false
        var cancelled = false
        var finished = false

        init(maximumBytes: Int, maximumLineBytes: Int, onLine: ((Data) throws -> Bool)?) {
            self.maximumBytes = maximumBytes
            self.maximumLineBytes = maximumLineBytes
            self.onLine = onLine
        }

        func start(_ request: URLRequest, configuration: URLSessionConfiguration,
                   deadline: TimeInterval, continuation: CheckedContinuation<(Data, URLResponse), Error>) {
            queue.addOperation {
                self.continuation = continuation
                if self.cancelled { self.finish(.failure(CancellationError())); return }
                let session = URLSession(configuration: configuration, delegate: self, delegateQueue: self.queue)
                self.session = session
                session.dataTask(with: request).resume()
                DispatchQueue.global().asyncAfter(deadline: .now() + deadline) { [weak self] in
                    guard let self = self else { return }
                    self.queue.addOperation {
                        self.finish(.failure(URLError(.timedOut)))
                    }
                }
            }
        }

        func cancel() {
            queue.addOperation {
                self.cancelled = true
                if self.continuation != nil { self.finish(.failure(CancellationError())) }
            }
        }

        private func finish(_ result: Result<(Data, URLResponse), Error>) {
            guard !finished else { return }
            finished = true
            let pending = continuation
            continuation = nil
            session?.invalidateAndCancel()
            session = nil
            pending?.resume(with: result)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                        didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            self.response = response
            streaming = onLine != nil && (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
            completionHandler(finished ? .cancel : .allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            guard !finished else { return }
            do {
                for byte in chunk {
                    count += 1
                    guard count <= maximumBytes else { throw HTTPTransferError.responseTooLarge }
                    if streaming, byte == 10 {
                        if try onLine?(data) == false {
                            guard let response = response else { throw URLError(.badServerResponse) }
                            finish(.success((Data(), response)))
                            return
                        }
                        data.removeAll(keepingCapacity: true)
                    } else {
                        data.append(byte)
                        if streaming, data.count > maximumLineBytes { throw HTTPTransferError.lineTooLarge }
                    }
                }
            } catch { finish(.failure(error)) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard !finished else { return }
            if let error = error { finish(.failure(error)); return }
            do {
                guard let response = response else { throw URLError(.badServerResponse) }
                if streaming, !data.isEmpty { _ = try onLine?(data) }
                finish(.success((streaming ? Data() : data, response)))
            } catch { finish(.failure(error)) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func read(_ request: URLRequest, timeout: TimeInterval,
                     maximumBytes: Int = 4 * 1024 * 1024,
                     maximumLineBytes: Int = 64 * 1024,
                     onLine: ((Data) throws -> Bool)? = nil) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let deadline = max(0.05, min(150, timeout))
        configuration.timeoutIntervalForRequest = deadline
        configuration.timeoutIntervalForResource = deadline
        var boundedRequest = request
        boundedRequest.timeoutInterval = deadline
        let transfer = Transfer(maximumBytes: maximumBytes, maximumLineBytes: maximumLineBytes, onLine: onLine)
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                transfer.start(boundedRequest, configuration: configuration, deadline: deadline, continuation: continuation)
            }
        }, onCancel: { transfer.cancel() })
    }
}
