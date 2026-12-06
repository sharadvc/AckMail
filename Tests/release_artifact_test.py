"""Validate the signed macOS bundle and run its existing headless entry points."""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
app = Path(sys.argv[1]).resolve()
with (app/'Contents/Info.plist').open('rb') as stream:
    info = plistlib.load(stream)
assert info['CFBundleIdentifier'] == 'com.sharad.boop'
root = Path(__file__).resolve().parents[1]
assert info['CFBundleShortVersionString'] == (root/'VERSION').read_text().strip()
assert info['CFBundleVersion'] == (root/'BUILD_NUMBER').read_text().strip()
assert info['LSMinimumSystemVersion'] == '14.0'
assert re.fullmatch(r'[a-f0-9]{40}|UNKNOWN', info['AckMailSourceRevision'])
if (root/'.git').exists():
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    assert info['AckMailSourceRevision'] == revision, 'Bundle was built from a different source revision'
binary = app/'Contents/MacOS/AckMail'
core = app/'Contents/Frameworks/libboop_core.dylib'
assert binary.is_file() and core.is_file() and os.access(binary, os.X_OK)
for path in app.rglob('*'):
    assert not path.is_symlink(), f'Unexpected bundle symlink: {path.name}'
    assert path.stat().st_mode & 0o022 == 0, f'Writable bundle resource: {path.name}'
subprocess.run(['plutil', '-lint', str(app/'Contents/Info.plist')], check=True)
for path in app.glob('Contents/Resources/*.lproj/Localizable.strings'):
    subprocess.run(['plutil', '-lint', str(path)], check=True, stdout=subprocess.DEVNULL)
subprocess.run(['codesign', '--verify', '--strict', '--deep', str(app)], check=True)
details = subprocess.run(['codesign', '-d', '--verbose=2', str(app)], capture_output=True, text=True, check=True)
assert 'runtime' in details.stderr, 'Hardened runtime is missing'
entitlement_output = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(app)], capture_output=True, check=True)
entitlements = plistlib.loads(entitlement_output.stdout) if entitlement_output.stdout.strip() else {}
if 'Signature=adhoc' in details.stderr:
    assert entitlements.get('com.apple.security.cs.disable-library-validation') is True
else:
    assert 'Authority=Apple Development' in details.stderr
    assert entitlements.get('com.apple.security.cs.disable-library-validation') is not True
assert entitlements.get('com.apple.security.app-sandbox') is not True
identifier = subprocess.check_output(['otool', '-D', str(core)], text=True).splitlines()[-1]
assert identifier == '@rpath/libboop_core.dylib', identifier
for flag in ('--coretest', '--featuretest'):
    subprocess.run([str(binary), flag], check=True, timeout=90)
print('Signed bundle, metadata, Rust relocation and headless app checks passed')
