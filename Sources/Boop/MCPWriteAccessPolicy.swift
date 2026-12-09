import Foundation

enum MCPWriteAccessPolicy {
    // A new key intentionally invalidates the older, less explicit permission.
    static let key = "mcpAutonomousWriteConsentV1"
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }

    /// The MCP client chooses the process arguments. They cannot grant itself
    /// account access, writes, or override other privacy preferences. A caller
    /// may still request a stricter disabled-only mode for diagnostics.
    static func restrictLaunchPreferences(in defaults: UserDefaults = .standard) {
        let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        let value = arguments["mcpEnabled"]
        let disabledNumber = (value as? NSNumber).map { !$0.boolValue } ?? false
        let disabledString = (value as? String).map { ["no", "false", "0"].contains($0.lowercased()) } ?? false
        let safe: [String: Any] = (disabledNumber || disabledString) ? ["mcpEnabled": false] : [:]
        defaults.setVolatileDomain(safe, forName: UserDefaults.argumentDomain)
    }
}
