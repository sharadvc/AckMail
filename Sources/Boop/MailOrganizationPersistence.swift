import Foundation

/// Legacy preferences are migrated without removing them. A corrupt canonical file
/// is preserved and must be recovered rather than silently replaced with defaults.
enum MailOrganizationPersistence {
    static func load(from url: URL, legacy: Data?) throws -> MailOrganization {
        if FileManager.default.fileExists(atPath: url.path) {
            return try JSONDecoder().decode(MailOrganization.self, from: Data(contentsOf: url))
        }
        guard let legacy else { return MailOrganization() }
        let value = try JSONDecoder().decode(MailOrganization.self, from: legacy)
        try save(value, to: url)
        return value
    }
    static func save(_ value: MailOrganization, to url: URL) throws {
        try PrivateFileStore.writeAtomically(JSONEncoder().encode(value), to: url)
    }
}
