import Foundation
import Security
import CryptoKit
import LocalAuthentication

struct AssistantQuotaWindow: Identifiable {
    let id: String
    let usedPercent: Double
    let reset: Date?
}

/// Independently implemented from the read-only endpoint approach documented by CodeNotch.
/// Credentials are borrowed in memory; never refreshed, modified, persisted or logged.
enum AssistantQuotaReader {
    struct Reading { let windows: [AssistantQuotaWindow]; let message: String; let retryAfter: TimeInterval? }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    static func windows(_ data: Data, engine: Assistant.Engine, now: Date = Date()) -> [AssistantQuotaWindow] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        func window(_ id: String, _ value: [String: Any], percent: String, reset: String) -> AssistantQuotaWindow? {
            guard let number = value[percent] as? NSNumber, number.doubleValue.isFinite, (0...100).contains(number.doubleValue) else { return nil }
            var date: Date?
            if let epoch = value[reset] as? NSNumber, epoch.doubleValue.isFinite { date = Date(timeIntervalSince1970: epoch.doubleValue) }
            if let text = value[reset] as? String {
                let formatter = ISO8601DateFormatter(); date = formatter.date(from: text)
                if date == nil { formatter.formatOptions.insert(.withFractionalSeconds); date = formatter.date(from: text) }
            }
            if date == nil, let seconds = value["reset_after_seconds"] as? NSNumber, seconds.doubleValue.isFinite, seconds.doubleValue >= 0 { date = now.addingTimeInterval(seconds.doubleValue) }
            return AssistantQuotaWindow(id: id, usedPercent: number.doubleValue, reset: date)
        }
        if engine == .codex, let limits = root["rate_limit"] as? [String: Any] {
            return [("5-hour", "primary_window"), ("Weekly", "secondary_window")].compactMap { id, key in
                guard let value = limits[key] as? [String: Any] else { return nil }
                let seconds = (value["limit_window_seconds"] as? NSNumber)?.intValue
                let label = seconds == 604800 ? "Weekly" : seconds == 18000 ? "5-hour" : id
                return window(label, value, percent: "used_percent", reset: "reset_at")
            }
        }
        if engine == .claude {
            var values = (root["limits"] as? [[String: Any]] ?? []).compactMap { value -> AssistantQuotaWindow? in
                guard let kind = value["kind"] as? String else { return nil }
                return window(kind, value, percent: "percent", reset: value["resetsAt"] != nil ? "resetsAt" : "resets_at")
            }
            for (id, key) in [("5-hour", "five_hour"), ("Weekly", "seven_day")] {
                if let value = root[key] as? [String: Any], let reading = window(id, value, percent: "utilization", reset: "resets_at"), !values.contains(where: { $0.id == id || $0.id == (id == "5-hour" ? "session" : "weekly") }) { values.append(reading) }
            }
            return values
        }
        return []
    }
    private static func credential(_ engine: Assistant.Engine) -> (String, String?)? {
        func json(_ url: URL) -> [String: Any]? {
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_048_576, let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        if engine == .codex {
            let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex"
            guard let tokens = json(URL(fileURLWithPath: home).appendingPathComponent("auth.json"))?["tokens"] as? [String: Any], let token = tokens["access_token"] as? String, !token.isEmpty, let account = tokens["account_id"] as? String, !account.isEmpty else { return nil }
            return (token, account)
        }
        let home = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
        let suffix = SHA256.hash(data: Data(home.utf8)).map { String(format: "%02x", $0) }.joined().prefix(8)
        for service in ["Claude Code-credentials-" + suffix, "Claude Code-credentials"] {
            let context = LAContext()
            context.interactionNotAllowed = true
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne, kSecUseAuthenticationContext as String: context]
            var result: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let oauth = root["claudeAiOauth"] as? [String: Any], let token = oauth["accessToken"] as? String, !token.isEmpty { return (token, nil) }
        }
        if let oauth = json(URL(fileURLWithPath: home).appendingPathComponent(".credentials.json"))?["claudeAiOauth"] as? [String: Any], let token = oauth["accessToken"] as? String, !token.isEmpty { return (token, nil) }
        return nil
    }
    static func fetch(_ engine: Assistant.Engine) async -> Reading {
        guard engine == .codex || engine == .claude else { return Reading(windows: [], message: "This provider does not expose a supported account-quota source here.", retryAfter: nil) }
        guard let credentials = await Task.detached(priority: .utility, operation: { credential(engine) }).value else { return Reading(windows: [], message: "Existing sign-in is unavailable to AckAI. Sign in with the provider’s CLI; protected Keychain entries are not prompted for in the background.", retryAfter: nil) }
        let url = URL(string: engine == .codex ? "https://chatgpt.com/backend-api/wham/usage" : "https://api.anthropic.com/api/oauth/usage")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bearer " + credentials.0, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let account = credentials.1 { request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id") }
        if engine == .claude { request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta") }
        let config = URLSessionConfiguration.ephemeral; config.httpShouldSetCookies = false; config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let audit = ConnectionAudit.begin(host: url.host!, port: 443, purpose: "AckAI quota · " + engine.title)
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            let ok = http?.statusCode == 200 && data.count <= 2_097_152
            ConnectionAudit.finish(audit, succeeded: ok)
            if http?.statusCode == 429 {
                let delay = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 300
                return Reading(windows: [], message: "Usage service asked us to wait before checking again.", retryAfter: max(60, min(3600, delay)))
            }
            guard ok else { return Reading(windows: [], message: http?.statusCode == 401 || http?.statusCode == 403 ? "Provider sign-in needs attention. AckAI will not refresh or change its credentials." : "Usage service is temporarily unavailable.", retryAfter: nil) }
            let values = windows(data, engine: engine)
            return Reading(windows: values, message: values.isEmpty ? "The provider returned no supported quota windows for this account." : "Account limits reported by the provider.", retryAfter: nil)
        } catch {
            ConnectionAudit.finish(audit, succeeded: false)
            return Reading(windows: [], message: "Couldn’t reach the usage service. Previous readings may be out of date.", retryAfter: nil)
        }
    }
}
