"""Run the production rules store against a deterministic disk failure, no app/mail access."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / 'Sources/Boop/AutonomyAndRules.swift').read_text()
store = source[source.index('final class UserRulesStore {'):source.index('enum AutonomyEngineTests {')]
stubs = '''import Foundation
struct MailError: LocalizedError { let message: String; init(_ text: String) { message = text }; var errorDescription: String? { message } }
struct MailMessage {}
struct UserMailRule: Codable { let id: UUID; var enabled: Bool; func matches(_ message: MailMessage) -> Bool { enabled } }
'''
driver = '''
@main struct RuleStorageTest {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let blocker = root.appendingPathComponent("not-a-directory")
        try Data("fixture".utf8).write(to: blocker)
        let failed = UserRulesStore(fileURL: blocker.appendingPathComponent("rules.json"))
        var refused = false
        do { try failed.add(UserMailRule(id: UUID(), enabled: true)) } catch { refused = true }
        guard refused, failed.all().isEmpty else { throw MailError("Failed rule write was reported as saved or changed live state") }
        let url = root.appendingPathComponent("rules.json")
        let store = UserRulesStore(fileURL: url)
        let rule = UserMailRule(id: UUID(), enabled: true)
        try store.add(rule)
        guard UserRulesStore(fileURL: url).all().count == 1 else { throw MailError("Rule add was not durable on return") }
        try store.setEnabled(false, id: rule.id)
        guard UserRulesStore(fileURL: url).all().first?.enabled == false else { throw MailError("Rule update not durable") }
        try store.delete(id: rule.id)
        guard UserRulesStore(fileURL: url).all().isEmpty else { throw MailError("Rule deletion not durable") }
        let corrupt = Data("not JSON".utf8)
        try corrupt.write(to: url)
        let damaged = UserRulesStore(fileURL: url)
        refused = false
        do { try damaged.add(rule) } catch { refused = true }
        guard refused, damaged.lastFailure != nil, try Data(contentsOf: url) == corrupt else { throw MailError("Corrupt rule file was overwritten") }
        print("Rule write failures preserve live state; durable add/update/delete; corrupt files preserved")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='ackmail-rule-storage-') as directory:
    path = Path(directory)
    fixture = path / 'rules.swift'
    fixture.write_text(stubs + store + driver)
    binary = path / 'rules-test'
    subprocess.run(['swiftc', str(root / 'Sources/Boop/PrivateFileStore.swift'), str(fixture), '-o', str(binary)], check=True, timeout=60)
    subprocess.run([str(binary), directory], check=True, timeout=10)
