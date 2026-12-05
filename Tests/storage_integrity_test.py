"""Durable writes, surfaced failures and index rollback regression."""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
private = (root/'Sources/Boop/PrivateFileStore.swift').read_text()
assert 'syncDirectory' in private, 'Atomic rename is not followed by directory fsync'
body = (root/'Sources/Boop/OfflineBodyStore.swift').read_text()
assert 'catch { }' not in body, 'Offline body write silently fails'
index = (root/'Sources/Boop/LocalSearchIndex.swift').read_text()
assert 'lastFailure' in index, 'Search index failures cannot be surfaced'

import subprocess
import tempfile
with tempfile.TemporaryDirectory(prefix='ackmail-file-driver-') as directory:
    driver = str(Path(directory)/'file-store')
    subprocess.run(['swiftc', 'Sources/Boop/PrivateFileStore.swift', 'Tests/private_file_store_driver.swift', '-o', driver], cwd=root, check=True, timeout=60)
    subprocess.run([driver], check=True, timeout=10)
assert '--storage-integrity-test' in (root/'Sources/Boop/SelfTest.swift').read_text()
subprocess.run(['.build/release/AckMail', '--selftest', '--storage-integrity-test'], cwd=root, check=True, timeout=30)
subprocess.run(['python3', '-B', 'Tests/phase1_journal_test.py'], cwd=root, check=True, timeout=60)
subprocess.run(['python3', '-B', 'Tests/phase0b_model_test.py', 'ModelTests.test_failed_snapshot_keeps_cursor_and_recovers_on_launch', 'ModelTests.test_directory_sync_failure_keeps_generation_unverified'], cwd=root, check=True, timeout=60)
print('Storage failure and durability regressions passed')
