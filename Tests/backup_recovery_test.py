"""SIGKILL the production restore function after its first replacement; no mailbox."""
from pathlib import Path
import json
import os
import plistlib
import signal
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
source = (root/'Sources/Boop/BackupRestore.swift').read_text()
start = source.index('    static func applyPending() throws {')
end = source.index('    static func selfTest()', start)
function = source[start:end]
needle = 'if let data = files[name] { try PrivateFileStore.writeAtomically(data, to: url) }'
assert needle in function, 'Restore write boundary changed; update fault instrumentation'
boundary = needle + '\n                else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }'
assert boundary in function
function = function.replace(boundary, boundary + '\n                if name == "accounts.json", getenv("ACKMAIL_RESTORE_KILL") != nil { kill(getpid(), SIGKILL) }')
# Compile the actual production function, adding a kill point only in this test
# copy. Stub unrelated account/history parsing; this fixture contains plain files.
preamble = r'''import Foundation
import Darwin
struct MailError: Error { init(_ message: String) {} }
struct ScheduledMail: Codable { var lastTried: Date?; var lastError: String? }
enum EncryptedHistoryStore { static func encrypt(_ data: Data, overrideKeyData: Data?) throws -> Data { data } }
@MainActor enum BackupRestore {
    struct Archive: Codable { var version: Int; var files: [String: Data]; var preferences: Data }
    static var directory = URL(fileURLWithPath: CommandLine.arguments[1])
    static var pending: URL { directory.appendingPathComponent("pending-restore.json") }
    static let names = ["accounts.json", "composer-draft.json"]
    static let testHistoryKey: Data? = nil
    static var domain: String { directory.lastPathComponent }
    static var defaults: UserDefaults { UserDefaults(suiteName: domain)! }
    static func allowed(_ key: String) -> Bool { true }
    static func validate(_ data: Data) throws -> Archive { try JSONDecoder().decode(Archive.self, from: data) }
'''
ending = r'''
}
@main @MainActor enum Driver {
    static func main() throws { try BackupRestore.applyPending() }
}
'''
with tempfile.TemporaryDirectory(prefix='ackmail-restore-driver-') as compiler, tempfile.TemporaryDirectory(prefix='ackmail-backup-recovery-') as directory:
    base = Path(directory)
    unit = Path(compiler)/'restore.swift'
    unit.write_text(preamble+function+ending)
    driver = str(Path(compiler)/'restore')
    subprocess.run(['swiftc', 'Sources/Boop/PrivateFileStore.swift', str(unit), '-o', driver], cwd=root, check=True, timeout=60)
    old = {'accounts.json': b'old account settings', 'composer-draft.json': b'newer unsent draft'}
    new = {'accounts.json': b'imported settings', 'composer-draft.json': b'older imported draft'}
    import base64
    archive = {'version': 1, 'files': {key: base64.b64encode(value).decode() for key, value in new.items()},
               'preferences': base64.b64encode(plistlib.dumps({})).decode()}
    for key, value in old.items(): (base/key).write_bytes(value)
    (base/'pending-restore.json').write_text(json.dumps(archive))
    result = subprocess.run([driver, directory], env={**os.environ, 'ACKMAIL_RESTORE_KILL': '1'})
    assert result.returncode == -signal.SIGKILL, result.returncode
    assert (base/'accounts.json').read_bytes() == new['accounts.json'], 'Kill did not follow first replacement'
    recovery = list(base.glob('restore-recovery-*.json'))
    assert len(recovery) == 1, 'Killed restore has no durable before-image for newer local data'
    saved = json.loads(recovery[0].read_text())
    assert {key: base64.b64decode(value) for key, value in saved['files'].items()} == old
    assert recovery[0].stat().st_mode & 0o777 == 0o600
    # User chooses the recovery archive in the normal restore flow.
    (base/'pending-restore.json').write_bytes(recovery[0].read_bytes())
    clean = {key: value for key, value in os.environ.items() if key != 'ACKMAIL_RESTORE_KILL'}
    subprocess.run([driver, directory], env=clean, check=True, timeout=10)
    assert {key: (base/key).read_bytes() for key in old} == old
print('Killed restore preserves an owner-only before-image and restores newer local data')
