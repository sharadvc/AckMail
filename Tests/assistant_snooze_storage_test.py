"""Run the production snooze methods with deterministic storage faults."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
source = (root / 'Sources/Boop/AppModel.swift').read_text()
methods = source[source.index('    private func saveSnoozed('):source.index('    func setFollowUpReminder(')]
preamble = '''import Foundation
struct MailError: Error { init(_ text: String) {} }
struct MailMessage: Codable { let id: String; var isRead = false }
struct SnoozedMail: Codable { let message: MailMessage; let until: Date }
enum Detail: Equatable { case message(String), empty }
final class Fixture {
 static var snoozeURL = URL(fileURLWithPath: "/unused")
 var snoozed: [String: SnoozedMail] = [:]
 var snoozedStoreError: String?
 var actionError: String?
 var notices: [String] = []
 var inboxMessages: [MailMessage] = []
 var detail = Detail.empty
 var peek: MailMessage?
 let metadataWriteQueue = DispatchQueue(label: "fixture")
 func showActionNotice(_ text: String) { notices.append(text) }
 func refreshDerivedSnapshots(inbox: [MailMessage]) {}
 func cachedMessage(_ id: String) -> MailMessage? { nil }
'''
driver = '''
 func run() throws {
   let message = MailMessage(id: "one")
   let blocker = Self.snoozeURL.deletingLastPathComponent()
   try Data().write(to: blocker)
   detail = .message(message.id)
   snooze(message, until: Date().addingTimeInterval(600))
   guard snoozed.isEmpty, actionError != nil, notices.isEmpty, detail == .message(message.id) else { fatalError("Failed snooze was published as successful") }
   try FileManager.default.removeItem(at: blocker)
   snooze(message, until: Date().addingTimeInterval(600))
   guard snoozed.count == 1, actionError == nil else { fatalError("Snooze not committed") }
   let saved = try JSONDecoder().decode([String:SnoozedMail].self, from: Data(contentsOf: Self.snoozeURL))
   guard saved.count == 1 else { fatalError("Snooze missing on disk") }
   try FileManager.default.removeItem(at: blocker)
   try Data().write(to: blocker)
   notices = []
   wake(message.id)
   guard snoozed.count == 1, actionError != nil, notices.isEmpty else { fatalError("Failed wake removed live reminder") }
   snoozed[message.id] = SnoozedMail(message: message, until: .distantPast)
   wakeDue()
   guard snoozed.count == 1, peek == nil else { fatalError("Failed due wake removed reminder") }
   try FileManager.default.removeItem(at: blocker)
   wake(message.id)
   guard snoozed.isEmpty, actionError == nil else { fatalError("Wake recovery failed") }
   print("Snooze persistence failure, reload, wake and due-wake tests passed")
 }
}
@main struct Main { static func main() throws { Fixture.snoozeURL = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("store/snoozed.json"); try Fixture().run() } }
'''
with tempfile.TemporaryDirectory(prefix='ackmail-snooze-') as directory:
    path = Path(directory)
    fixture = path / 'fixture.swift'
    fixture.write_text(preamble + methods + driver)
    binary = path / 'test'
    subprocess.run(['swiftc', str(root/'Sources/Boop/PrivateFileStore.swift'), str(fixture), '-o', str(binary)], check=True, timeout=60)
    subprocess.run([str(binary), directory], check=True, timeout=15)
