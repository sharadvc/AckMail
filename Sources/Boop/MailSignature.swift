import Foundation

enum MailSignature {
    private static let accountSignaturesKey = "ackmail.signatures.v1"

    /// Account-specific signatures override the legacy global signature. An
    /// explicitly empty override lets an account opt out of the global one.
    static func forAccount(_ accountID: UUID?) -> String {
        guard let accountID,
              let data = UserDefaults.standard.data(forKey: accountSignaturesKey),
              let signatures = try? JSONDecoder().decode([String: String].self, from: data),
              let signature = signatures[accountID.uuidString] else {
            return UserDefaults.standard.string(forKey: "ackmail.signature") ?? ""
        }
        return signature
    }

    static func accountOverrides() -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: accountSignaturesKey),
              let signatures = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return signatures
    }

    static func saveAccountOverrides(_ signatures: [String: String]) {
        guard let data = try? JSONEncoder().encode(signatures) else { return }
        UserDefaults.standard.set(data, forKey: accountSignaturesKey)
    }

    static func initial(_ signature: String) -> String {
        let clean = signature.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "" : "\n\n" + clean
    }

    static func adding(to body: String, signature: String) -> String {
        let clean = signature.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return body }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(clean) else { return body }
        if body.isEmpty { return initial(clean) }
        let separator = body.hasSuffix("\n\n") ? "" : (body.hasSuffix("\n") ? "\n" : "\n\n")
        return body + separator + clean
    }

    static func preserving(from original: String, replacement: String, signature: String) -> String {
        let clean = signature.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, original.contains(clean) else { return replacement }
        return adding(to: replacement, signature: clean)
    }

    static func replacingInitial(from oldSignature: String, with newSignature: String, in body: String) -> String {
        let oldPrefix = initial(oldSignature)
        let newPrefix = initial(newSignature)
        if !oldPrefix.isEmpty, body.hasPrefix(oldPrefix) {
            return newPrefix + String(body.dropFirst(oldPrefix.count))
        }
        return body.isEmpty ? newPrefix : body
    }
}
