import Foundation

struct ToolOutcome: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case success, partial, refused, failed }
    struct Evidence: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case body, headers, preview, attachment, metadata }
        let id: String
        let kind: Kind
    }
    struct Coverage: Codable, Equatable, Sendable {
        let total: Int
        let returned: Int
        let bodiesRead: Int
        var previewFallbackIDs: [String] = []
        var failedIDs: [String] = []
        var truncated: Bool = false
    }
    var status: Status
    var evidence: [Evidence]
    var coverage: Coverage?
    var affectedIDs: [String]
    var userMessage: String
    static func success(_ message: String, evidence: [Evidence] = [], coverage: Coverage? = nil, affectedIDs: [String] = []) -> Self {
        Self(status: .success, evidence: evidence, coverage: coverage, affectedIDs: affectedIDs, userMessage: message)
    }
    static func partial(_ message: String, evidence: [Evidence] = [], coverage: Coverage? = nil, affectedIDs: [String] = []) -> Self {
        Self(status: .partial, evidence: evidence, coverage: coverage, affectedIDs: affectedIDs, userMessage: message)
    }
    static func refused(_ message: String) -> Self { Self(status: .refused, evidence: [], coverage: nil, affectedIDs: [], userMessage: message) }
    static func failed(_ message: String) -> Self { Self(status: .failed, evidence: [], coverage: nil, affectedIDs: [], userMessage: message) }
    var bodyEvidenceIDs: [String] { evidence.filter { $0.kind == .body || $0.kind == .attachment }.map(\.id) }
    var modelText: String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        do { return String(decoding: try encoder.encode(self), as: UTF8.self) }
        catch { return #"{"status":"failed","userMessage":"Tool outcome encoding failed","evidence":[],"affectedIDs":[]}"# }
    }
    func withMessage(_ message: String) -> Self { var copy = self; copy.userMessage = message; return copy }
}
