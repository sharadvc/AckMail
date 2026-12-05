import Foundation
import Network
import CryptoKit
import AppKit

enum OAuthProvider: String, Codable {
    case microsoft

    var title: String { "Microsoft" }
    var authURL: String { "https://login.microsoftonline.com/common/oauth2/v2.0/authorize" }
    var tokenURL: String { "https://login.microsoftonline.com/common/oauth2/v2.0/token" }
    var scope: String { "https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send offline_access" }
    /// Public application identifier; OAuth desktop clients cannot keep an ID secret.
    var clientID: String { "af856fc3-33d0-4db4-8110-ff1a088b1387" }
}

struct OAuthTokens: Codable {
    var access: String
    var refresh: String
    var expires: Date
}

private final class OAuthStartContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UInt16, Error>?
    init(_ continuation: CheckedContinuation<UInt16, Error>) { self.continuation = continuation }
    func finish(_ result: Result<UInt16, Error>) {
        lock.lock()
        let current = continuation
        continuation = nil
        lock.unlock()
        current?.resume(with: result)
    }
}

/// Tiny one-shot HTTP server on the loopback interface that catches the OAuth redirect.
final class Loopback: @unchecked Sendable {
    private let listener: NWListener
    private let expectedState: String?
    private let callbackTimeout: TimeInterval
    private let lock = NSLock()
    private var cont: CheckedContinuation<[String: String], Error>?
    private var pending: Result<[String: String], Error>?

    init(expectedState: String? = nil, callbackTimeout: TimeInterval = 10) throws {
        self.expectedState = expectedState
        self.callbackTimeout = callbackTimeout
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback
        listener = try NWListener(using: p)
    }

    func start(startupTimeout: TimeInterval = 10, startListener: ((NWListener) -> Void)? = nil) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<UInt16, Error>) in
            let once = OAuthStartContinuation(c)
            let timeout = DispatchWorkItem { [listener] in
                once.finish(.failure(MailError("Could not open the local sign-in callback before its deadline.")))
                listener.cancel()
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + startupTimeout, execute: timeout)
            listener.stateUpdateHandler = { [listener] st in
                switch st {
                case .ready:
                    timeout.cancel()
                    if let port = listener.port?.rawValue { once.finish(.success(port)) }
                    else { once.finish(.failure(MailError("Could not open the local sign-in callback."))) }
                case .failed(let e): timeout.cancel(); once.finish(.failure(e))
                case .cancelled: timeout.cancel(); once.finish(.failure(CancellationError()))
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            if let startListener { startListener(listener) }
            else { listener.start(queue: .global()) }
        }
    }

    func wait(timeout: TimeInterval = 240) async throws -> [String: String] {
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.finish(.failure(MailError("Sign-in timed out. Try again.")))
        }
        return try await withCheckedThrowingContinuation { c in
            lock.lock()
            if let r = pending { lock.unlock(); c.resume(with: r) } else { cont = c; lock.unlock() }
        }
    }

    func stop() { listener.cancel() }

    private func finish(_ r: Result<[String: String], Error>) {
        lock.lock(); defer { lock.unlock() }
        guard pending == nil else { return }
        pending = r
        if let c = cont { cont = nil; c.resume(with: r) }
    }

    private func handle(_ conn: NWConnection) {
        let timeout = DispatchWorkItem { conn.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + callbackTimeout, execute: timeout)
        conn.start(queue: .global())
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            defer { timeout.cancel() }
            guard let data, let req = String(data: data, encoding: .utf8),
                  let line = req.split(separator: "\r\n").first else { conn.cancel(); return }
            let parts = line.split(separator: " ")
            var params = [String: String]()
            if parts.count > 1, let comps = URLComponents(string: "http://localhost" + parts[1]) {
                for i in comps.queryItems ?? [] { params[i.name] = i.value ?? "" }
            }
            let validState = self?.expectedState.map { params["state"] == $0 } ?? true
            let ok = validState && params["code"] != nil
            let html = "<html><body style='font:16px -apple-system;text-align:center;margin-top:80px'><h2>\(ok ? "You're signed in" : "Sign-in failed")</h2><p>You can close this tab and go back to AckMail.</p></body></html>"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
            conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
            if validState && (params["code"] != nil || params["error"] != nil) { self?.finish(.success(params)) }
        }
    }
}

enum OAuth {
    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
    private static let refreshGate = OAuthRefreshGate()
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 25
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        return URLSession(configuration: cfg, delegate: RejectRedirects(), delegateQueue: nil)
    }()

    private static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func pkceChallenge(_ verifier: String) -> String {
        b64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func xoauth2(user: String, token: String) -> String {
        Data("user=\(user)\u{1}auth=Bearer \(token)\u{1}\u{1}".utf8).base64EncodedString()
    }

    /// Blocking form POST. Call from a background thread.
    private static func post(_ url: String, _ form: [String: String], timeout: TimeInterval = 25) throws -> [String: Any] {
        guard let endpoint = URL(string: url), endpoint.host != nil else {
            throw MailError("Could not create the Microsoft token URL.")
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = min(20, timeout)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        req.httpBody = Data(form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
        let sem = DispatchSemaphore(value: 0)
        var out: Data?, err: Error?, response: URLResponse?
        let task = session.dataTask(with: req) { d, r, e in out = d; response = r; err = e; sem.signal() }
        task.resume()
        guard sem.wait(timeout: .now() + timeout) == .success else {
            task.cancel()
            throw MailError("Microsoft sign-in timed out. Try again.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let host = req.url?.host { ConnectionAudit.record(host: host, port: req.url?.port ?? 443, purpose: "Microsoft OAuth", succeeded: err == nil && (200..<300).contains(status)) }
        if let err { throw MailError(err.localizedDescription) }
        if !(200..<300).contains(status) {
            if (400..<500).contains(status), let out,
               let json = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any],
               let error = json["error"] as? String {
                if error == "invalid_grant", form["grant_type"] == "refresh_token" {
                    throw MailError("Microsoft sign-in expired or was revoked. Reconnect this account in Settings.")
                }
                throw MailError((json["error_description"] as? String) ?? "\(error)")
            }
            throw MailError("Microsoft sign-in returned HTTP \(status).")
        }
        guard let out, let json = try? JSONSerialization.jsonObject(with: out) as? [String: Any] else { throw MailError("Unexpected response from \(url)") }
        if let e = json["error"] {
            throw MailError((json["error_description"] as? String) ?? "\(e)")
        }
        return json
    }

    static func testPost(_ url: String, timeout: TimeInterval = 25) throws {
        _ = try post(url, ["grant_type": "refresh_token", "refresh_token": "fixture-secret"], timeout: timeout)
    }

    private static func tokens(from json: [String: Any], fallbackRefresh: String?) throws -> OAuthTokens {
        guard let access = json["access_token"] as? String else { throw MailError("No access token returned.") }
        let refresh = (json["refresh_token"] as? String) ?? fallbackRefresh
        guard let refresh else { throw MailError("No refresh token returned. Remove the app from your account's connected apps and try again.") }
        let secs = (json["expires_in"] as? Double) ?? 3600
        return OAuthTokens(access: access, refresh: refresh, expires: Date().addingTimeInterval(secs))
    }

    static func keychainKey(_ a: Account) -> String { "oauth-" + a.id.uuidString }

    /// Current access token for an OAuth account, refreshing if needed. Call from a background thread.
    static func accessToken(_ a: Account) throws -> String {
        try refreshGate.run(account: a.id) { try loadOrRefreshToken(a) }
    }

    private static func loadOrRefreshToken(_ a: Account) throws -> String {
        guard let p = a.oauth, let s = Keychain.get(keychainKey(a)), var t = try? JSONDecoder().decode(OAuthTokens.self, from: Data(s.utf8)) else {
            throw MailError("This account needs to be signed in again.")
        }
        if t.expires > Date().addingTimeInterval(60) { return t.access }
        let clientID = a.oauthClientID ?? p.clientID
        guard !clientID.isEmpty else { throw MailError("Microsoft app registration is missing. Reconnect this account with its application ID.") }
        var form = ["grant_type": "refresh_token", "refresh_token": t.refresh, "client_id": clientID]
        if p == .microsoft { form["scope"] = p.scope }
        t = try tokens(from: try post(p.tokenURL, form), fallbackRefresh: t.refresh)
        let d = try JSONEncoder().encode(t)
        try Keychain.set(String(decoding: d, as: UTF8.self), for: keychainKey(a))
        return t.access
    }

    /// Opens the browser, waits for the redirect, exchanges the code.
    static func signIn(_ p: OAuthProvider, email: String, clientID: String) async throws -> OAuthTokens {
        guard !clientID.isEmpty else { throw MailError("Enter the Microsoft application (client) ID first.") }
        var verifierBytes = [UInt8](repeating: 0, count: 48)
        var stateBytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, verifierBytes.count, &verifierBytes) == errSecSuccess,
              SecRandomCopyBytes(kSecRandomDefault, stateBytes.count, &stateBytes) == errSecSuccess else {
            throw MailError("Could not create a secure Microsoft sign-in request. Try again.")
        }
        let verifier = b64url(Data(verifierBytes))
        let challenge = pkceChallenge(verifier)
        let state = b64url(Data(stateBytes))
        let server = try Loopback(expectedState: state)
        let port = try await server.start()
        defer { server.stop() }
        let redirect = "http://localhost:\(port)"

        guard var c = URLComponents(string: p.authURL) else {
            throw MailError("Could not create the Microsoft sign-in URL.")
        }
        c.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: p.scope),
            .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state), .init(name: "login_hint", value: email),
            .init(name: "prompt", value: "select_account"),
        ]
        guard let authorizationURL = c.url else { throw MailError("Could not create the Microsoft sign-in URL.") }
        let opened = await MainActor.run { NSWorkspace.shared.open(authorizationURL) }
        guard opened else { throw MailError("Could not open the browser for Microsoft sign-in.") }
        let params = try await server.wait()
        if let e = params["error"] { throw MailError(params["error_description"] ?? e) }
        guard params["state"] == state, let code = params["code"] else { throw MailError("Sign-in response didn't match. Try again.") }

        let form = ["grant_type": "authorization_code", "code": code, "client_id": clientID, "redirect_uri": redirect, "code_verifier": verifier]
        let json = try await AppModel.background { try post(p.tokenURL, form) }
        if p == .microsoft, let granted = json["scope"] as? String {
            let scopes = granted.split(separator: " ").map { $0.lowercased() }
            guard scopes.contains(where: { $0 == "imap.accessasuser.all" || $0 == "https://outlook.office.com/imap.accessasuser.all" }) else {
                throw MailError("Microsoft did not grant IMAP access. Sign in again and allow access to your mailbox.")
            }
        }
        return try tokens(from: json, fallbackRefresh: nil)
    }
}
