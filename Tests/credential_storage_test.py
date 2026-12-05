"""Credential storage and backup disclosure source contract."""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
quota = (root/'Sources/Boop/AssistantQuotaReader.swift').read_text()
assert 'auth.json' not in quota and '.credentials.json' not in quota, 'Quota reader consumes plaintext credential files'
settings = (root/'Sources/Boop/Settings.swift').read_text()
assert 'This backup is unencrypted' in settings, 'Backup export has no explicit unencrypted warning'
assert 'FileVault' in (root/'README.md').read_text(), 'No at-rest protection recommendation'

assert settings.index('This backup is unencrypted') < settings.index('let panel = NSSavePanel()', settings.index('private func exportBackup()'))
oauth = (root/'Sources/Boop/OAuth.swift').read_text()
assert 'let challenge = pkceChallenge(verifier)' in oauth
assert '.init(name: "code_challenge_method", value: "S256")' in oauth
assert 'Keychain.set' in oauth and 'code_verifier' in oauth
keychain = (root/'Sources/Boop/Keychain.swift').read_text()
assert 'kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly' in keychain
import subprocess
subprocess.run(['.build/release/AckMail', '--backuptest'], cwd=root, check=True, timeout=15)
subprocess.run(['.build/release/AckMail', '--selftest', '--oauthtest'], cwd=root, check=True, timeout=15)
print('Keychain credential source, backup exclusion/disclosure and PKCE checks passed')
