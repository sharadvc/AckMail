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
    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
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
        let session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var boundedRequest = request
        boundedRequest.timeoutInterval = deadline
        let (bytes, response) = try await session.bytes(for: boundedRequest)
        let stream = onLine != nil && (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
        var data = Data()
        var count = 0
        for try await byte in bytes {
            try Task.checkCancellation()
            count += 1
            guard count <= maximumBytes else { throw HTTPTransferError.responseTooLarge }
            if stream, byte == 10 {
                if try onLine?(data) == false { return (Data(), response) }
                data.removeAll(keepingCapacity: true)
            } else {
                data.append(byte)
                if stream, data.count > maximumLineBytes { throw HTTPTransferError.lineTooLarge }
            }
        }
        if stream, !data.isEmpty { _ = try onLine?(data) }
        return (stream ? Data() : data, response)
    }
}
