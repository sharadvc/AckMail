"""Exercise loopback policy and both production protocol guards."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix='ackmail-transport-security-') as directory:
    driver = str(Path(directory) / 'transport-test')
    subprocess.run(['swiftc', 'Sources/Boop/MailTransportSecurity.swift',
                    'Tests/transport_security_driver.swift', '-o', driver], cwd=root, check=True, timeout=60)
    subprocess.run([driver], check=True, timeout=10)
subprocess.run(['.build/release/AckMail', '--selftest', '--transport-security-test'], cwd=root, check=True, timeout=10)
