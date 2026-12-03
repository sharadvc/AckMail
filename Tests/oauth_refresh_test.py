"""Run the account refresh concurrency fixture against the production gate."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix='ackmail-oauth-refresh-') as directory:
    binary = Path(directory) / 'oauth-refresh'
    subprocess.run(['swiftc', 'Sources/Boop/OAuthRefreshGate.swift',
                    'Tests/oauth_refresh_driver.swift', '-o', binary],
                   cwd=root, check=True, timeout=60)
    subprocess.run([binary], check=True, timeout=10)
