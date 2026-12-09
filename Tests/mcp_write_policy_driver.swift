import Foundation

@main enum MCPWritePolicyDriver {
    static func main() {
        if CommandLine.arguments.contains("--argument-probe") {
            let defaults = UserDefaults.standard
            precondition(defaults.bool(forKey: "mcpEnabled"), "fixture did not inject argument preference")
            precondition(defaults.bool(forKey: MCPWriteAccessPolicy.key), "fixture did not inject write preference")
            MCPWriteAccessPolicy.restrictLaunchPreferences(in: defaults)
            precondition(!defaults.bool(forKey: "mcpEnabled"), "argument enabled MCP")
            precondition(!MCPWriteAccessPolicy.isEnabled(in: defaults), "argument enabled MCP writes")
            print("MCP launch arguments cannot grant permissions")
            return
        }
        let name = "ackmail-mcp-policy-" + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: name) else { fatalError("fixture defaults unavailable") }
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "mcpWriteEnabled")
        precondition(!MCPWriteAccessPolicy.isEnabled(in: defaults), "legacy setting must not grant new consent")
        defaults.set(true, forKey: MCPWriteAccessPolicy.key)
        precondition(MCPWriteAccessPolicy.isEnabled(in: defaults))
        defaults.set(false, forKey: MCPWriteAccessPolicy.key)
        precondition(!MCPWriteAccessPolicy.isEnabled(in: defaults))
        defaults.setVolatileDomain(["mcpEnabled": true, MCPWriteAccessPolicy.key: true,
                                    "mcpAllowedAccountIDs": ["injected"], "aiBodyAccess": true],
                                   forName: UserDefaults.argumentDomain)
        MCPWriteAccessPolicy.restrictLaunchPreferences(in: defaults)
        precondition(!defaults.bool(forKey: "mcpEnabled"))
        precondition(!MCPWriteAccessPolicy.isEnabled(in: defaults))
        precondition(defaults.stringArray(forKey: "mcpAllowedAccountIDs") == nil)
        precondition(!defaults.bool(forKey: "aiBodyAccess"))
        defaults.setVolatileDomain(["mcpEnabled": "NO", MCPWriteAccessPolicy.key: true],
                                   forName: UserDefaults.argumentDomain)
        MCPWriteAccessPolicy.restrictLaunchPreferences(in: defaults)
        precondition(!defaults.bool(forKey: "mcpEnabled"))
        precondition(!MCPWriteAccessPolicy.isEnabled(in: defaults))
        print("MCP write requests require fresh explicit consent")
    }
}
