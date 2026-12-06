"""Exercise production organization IO and its real schema in a disposable directory."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
models = (root / 'Sources/Boop/Models.swift').read_text()
schema = models[models.index('struct MailOrganization: Codable {'):models.index('enum MailThreadStyle {')]
preamble = '''import Foundation
struct MailError: LocalizedError { let message: String; init(_ text: String) { message = text }; var errorDescription: String? { message } }
enum MailCategory: String, Codable { case primary, updates, promotions }
struct MailMessage { let accountID: UUID; let id: String; let messageID: String }
'''
driver = '''
@main struct OrganizationTest {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let url = root.appendingPathComponent("organization.json")
        var value = MailOrganization(); value.labels = ["Legacy label"]
        let legacy = try JSONEncoder().encode(value)
        let loaded = try MailOrganizationPersistence.load(from: url, legacy: legacy)
        guard loaded.labels == value.labels, FileManager.default.fileExists(atPath: url.path) else { throw MailError("Migration failed") }
        value.labels = ["New label"]
        try MailOrganizationPersistence.save(value, to: url)
        guard try MailOrganizationPersistence.load(from: url, legacy: legacy).labels == value.labels else { throw MailError("Legacy prefs overrode canonical file") }
        let corrupt = Data("corrupt fixture".utf8)
        try corrupt.write(to: url)
        var refused = false
        do { _ = try MailOrganizationPersistence.load(from: url, legacy: legacy) } catch { refused = true }
        guard refused, try Data(contentsOf: url) == corrupt else { throw MailError("Corrupt file was discarded") }
        let blocker = root.appendingPathComponent("not-directory")
        try Data().write(to: blocker)
        refused = false
        do { try MailOrganizationPersistence.save(value, to: blocker.appendingPathComponent("data")) } catch { refused = true }
        guard refused else { throw MailError("Write failure ignored") }
        print("Organization migration, durable reload, corruption preservation and disk-failure tests passed")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='ackmail-organization-') as directory:
    path = Path(directory)
    fixture = path / 'schema.swift'
    fixture.write_text(preamble + schema + driver)
    binary = path / 'test'
    subprocess.run(['swiftc', str(root/'Sources/Boop/PrivateFileStore.swift'), str(root/'Sources/Boop/MailOrganizationPersistence.swift'), str(fixture), '-o', str(binary)], check=True, timeout=60)
    subprocess.run([str(binary), directory], check=True, timeout=10)
