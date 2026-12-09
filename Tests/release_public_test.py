"""Simulate public packaging; no signing identity or network is used."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

source = Path(__file__).resolve().parent.parent
identity = 'A' * 40
fake_tool = r'''#!/usr/bin/env python3
import json, os, pathlib, sys, zipfile
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
if name == 'security':
    print('  1) ' + 'A' * 40 + ' "Developer ID Application: Fixture (TEAM)"')
elif name == 'codesign':
    if '-d' in args and '--entitlements' not in args:
        print('Authority=Developer ID Application: Fixture\nflags=0x10000(runtime)', file=sys.stderr)
elif name == 'ditto':
    if '-c' in args:
        app, target = map(pathlib.Path, args[-2:])
        with zipfile.ZipFile(target, 'w') as archive:
            for path in app.rglob('*'):
                if path.is_file(): archive.write(path, path.relative_to(app.parent))
    else:
        archive, target = map(pathlib.Path, args[-2:])
        with zipfile.ZipFile(archive) as value: value.extractall(target)
elif name == 'xcrun':
    if args[:2] == ['notarytool', 'submit']:
        print(json.dumps({'status': os.environ.get('FAKE_NOTARY_STATUS', 'Accepted'), 'id': '11111111-1111-4111-8111-111111111111'}))
        if os.environ.get('FAKE_NOTARY_EXIT'): sys.exit(1)
    elif args[:2] == ['notarytool', 'log']:
        print('Fixture notarization log retrieved')
        issues = [{'severity': 'warning'}] if os.environ.get('FAKE_NOTARY_WARNING') else []
        pathlib.Path(args[-1]).write_text(json.dumps({'issues': issues}))
    elif args[:2] == ['stapler', 'staple']:
        (pathlib.Path(args[-1]) / 'Contents' / 'ticket').write_text('fixture ticket')
    elif args[:2] == ['stapler', 'validate']:
        if not (pathlib.Path(args[-1]) / 'Contents' / 'ticket').exists(): sys.exit(1)
elif name == 'spctl':
    if not (pathlib.Path(args[-1]) / 'Contents' / 'ticket').exists(): sys.exit(1)
'''

with tempfile.TemporaryDirectory(prefix='ackmail-public-test-') as tmp:
    base = Path(tmp)
    root = base / 'repo'; root.mkdir()
    tools = base / 'tools'; tools.mkdir()
    script = (source / 'release-public.sh').read_text()
    for path in ('/usr/bin/security', '/usr/bin/codesign', '/usr/bin/ditto', '/usr/bin/xcrun', '/usr/sbin/spctl'):
        tool = tools / Path(path).name
        tool.write_text(fake_tool); tool.chmod(0o755)
        assert path in script
        script = script.replace(path, str(tool))
    (root / 'release-public.sh').write_text(script)
    (root / 'build.sh').write_text('''#!/bin/bash
set -e
mkdir -p "$ACKMAIL_APP_PATH/Contents/MacOS" "$ACKMAIL_APP_PATH/Contents/Frameworks"
printf '#!/bin/bash\\nexit 0\\n' > "$ACKMAIL_APP_PATH/Contents/MacOS/AckMail"
chmod +x "$ACKMAIL_APP_PATH/Contents/MacOS/AckMail"
touch "$ACKMAIL_APP_PATH/Contents/Frameworks/libboop_core.dylib"
''')
    (root / 'Tests').mkdir()
    (root / 'Tests/release_artifact_test.py').write_text('pass\n')
    subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
    subprocess.run(['git', 'config', 'user.email', 'fixture@example.test'], cwd=root, check=True)
    subprocess.run(['git', 'config', 'user.name', 'Fixture'], cwd=root, check=True)
    subprocess.run(['git', 'add', '.'], cwd=root, check=True)
    subprocess.run(['git', 'commit', '-qm', 'fixture'], cwd=root, check=True)
    output = base / 'output'; output.mkdir()
    env = dict(os.environ, ACKMAIL_DEVELOPER_ID=identity, ACKMAIL_NOTARY_PROFILE='fixture')
    def run(name, **extra):
        return subprocess.run(['/bin/bash', str(root / 'release-public.sh'), str(output / name)],
                              env=dict(env, **extra), capture_output=True, text=True, timeout=30)
    rejected = run('rejected.zip', FAKE_NOTARY_STATUS='Invalid', FAKE_NOTARY_EXIT='1')
    assert rejected.returncode != 0 and not (output / 'rejected.zip').exists(), rejected.stderr
    assert '11111111-1111-4111-8111-111111111111' in rejected.stdout and 'Fixture notarization log retrieved' in rejected.stdout, rejected.stdout
    warning = run('warning.zip', FAKE_NOTARY_WARNING='1')
    assert warning.returncode != 0 and not (output / 'warning.zip').exists(), warning.stderr
    success = run('AckMail.zip')
    assert success.returncode == 0, success.stdout + success.stderr
    archive = output / 'AckMail.zip'
    with zipfile.ZipFile(archive) as value:
        assert 'AckMail.app/Contents/ticket' in value.namelist(), 'Final ZIP lacks the stapled ticket'
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    assert (output / 'AckMail.zip.sha256').read_text() == digest + '  AckMail.zip\n'
    provenance = json.loads((output / 'AckMail.zip.provenance.json').read_text())
    assert provenance['sha256'] == digest and len(provenance['revision']) == 40
    assert run('AckMail.zip').returncode != 0, 'Existing artifact was not protected'
    (root / 'untracked.swift').write_text('fixture')
    dirty = run('dirty.zip')
    assert dirty.returncode != 0 and not (output / 'dirty.zip').exists(), dirty.stderr
print('Public packaging simulation: accepted, rejected, warning, dirty-source and collision gates passed; no real signing or notarization')
