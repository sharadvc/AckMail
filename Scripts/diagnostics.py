#!/usr/bin/env python3
"""Create metadata-only diagnostics; never read mail data, preferences or logs."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import subprocess
import zipfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('output', type=Path)
parser.add_argument('--app', type=Path, default=Path.home()/'Applications/AckMail.app')
args = parser.parse_args()
if not args.output.is_absolute() or args.output.suffix != '.zip':
    parser.error('Choose an absolute, new .zip path')
try:
    with (args.app/'Contents/Info.plist').open('rb') as stream:
        info = plistlib.load(stream)
except (OSError, plistlib.InvalidFileException):
    info = {}

def safe(value, pattern):
    return value if isinstance(value, str) and re.fullmatch(pattern, value) else 'UNKNOWN'

verified = False
if info.get('CFBundleIdentifier') == 'com.sharad.boop':
    try:
        verified = subprocess.run(['codesign', '--verify', '--strict', '--deep', str(args.app)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        pass
metadata = {
    'format': 1,
    'collected_utc': datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
    'app_version': safe(info.get('CFBundleShortVersionString'), r'\d+\.\d+\.\d+(?:-rc\d+)?'),
    'app_build': safe(info.get('CFBundleVersion'), r'\d{1,10}'),
    'source_revision': safe(info.get('AckMailSourceRevision'), r'[a-f0-9]{40}'),
    'macos_version': safe(platform.mac_ver()[0], r'[0-9.]{1,20}'),
    'architecture': safe(platform.machine(), r'arm64|x86_64'),
    'signature_integrity': verified,
}
fd = os.open(args.output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
with os.fdopen(fd, 'wb') as stream:
    with zipfile.ZipFile(stream, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr('ackmail-diagnostics.json', json.dumps(metadata, indent=2) + '\n')
        archive.writestr('CONTENTS.txt', 'Metadata only. No account inventory, preferences, logs, message content, headers, addresses, credentials, hostname or user paths were collected.\n')
print('Created metadata-only diagnostic ZIP.')
