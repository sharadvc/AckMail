import Foundation

enum PrivacySafeDiagnostic {
    /// Server and provider error descriptions may echo addresses, tokens or content.
    static func error(_ error: Error) -> String {
        "Operation failed (code \((error as NSError).code))."
    }
}
