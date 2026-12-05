"""Canary fixture verifies diagnostics omit arbitrary plist fields and mail data."""
from pathlib import Path
import json
import plistlib
import subprocess
import tempfile
import zipfile
with tempfile.TemporaryDirectory(prefix='ackmail-diagnostic-') as directory:
    root = Path(directory)
    app = root/'AckMail.app'
    (app/'Contents').mkdir(parents=True)
    canary = 'CANARY-private-address@example.test-body-token'
    (root/'accounts.json').write_text(canary)
    (app/'Contents/Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'com.sharad.boop', 'CFBundleShortVersionString': canary,
        'CFBundleVersion': '2', 'AckMailSourceRevision': 'a'*40, 'private_message': canary,
    }))
    archive = root/'diagnostics.zip'
    command = ['python3', '-B', 'Scripts/diagnostics.py', str(archive), '--app', str(app)]
    subprocess.run(command, check=True, timeout=20)
    with zipfile.ZipFile(archive) as result:
        assert set(result.namelist()) == {'ackmail-diagnostics.json', 'CONTENTS.txt'}
        combined = b''.join(result.read(name) for name in result.namelist())
        assert canary.encode() not in combined and str(root).encode() not in combined
        metadata = json.loads(result.read('ackmail-diagnostics.json'))
        assert metadata['app_version'] == 'UNKNOWN' and metadata['app_build'] == '2'
    assert archive.stat().st_mode & 0o777 == 0o600
    original = archive.read_bytes()
    refused = subprocess.run(command, capture_output=True, timeout=20)
    assert refused.returncode != 0 and archive.read_bytes() == original
print('Diagnostic canaries, private permissions and overwrite refusal passed')
