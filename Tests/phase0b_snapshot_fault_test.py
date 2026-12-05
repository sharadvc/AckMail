"""Crash consistency of the actual three-file snapshot write sequence.

This is deliberately expected to fail until snapshots become atomic. It tests
the persistence seam, not app relaunch, index state or remote reconciliation.
"""
from pathlib import Path
import os
import signal
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent


class SnapshotFaultTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.compiler_dir = tempfile.TemporaryDirectory(prefix='ackmail-fault-compiler-')
        cls.binary = str(Path(cls.compiler_dir.name) / 'driver')
        subprocess.run(['swiftc', str(ROOT / 'Sources/Boop/PrivateFileStore.swift'),
                        str(ROOT / 'Sources/Boop/SyncSnapshotPersistence.swift'),
                        str(ROOT / 'Tests/snapshot_fault_driver.swift'), '-o', cls.binary], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.compiler_dir.cleanup()

    def test_snapshot_is_atomic_at_write_boundaries(self):
        for boundary in ('after-cache', 'after-validity', 'after-watermark'):
            with self.subTest(boundary=boundary), tempfile.TemporaryDirectory(prefix='ackmail-snapshot-fault-') as directory:
                result = subprocess.run([self.binary, directory], env={**os.environ, 'BOOP_FAULT': boundary})
                self.assertEqual(result.returncode, -signal.SIGKILL, 'fault point was not reached')
                values = [(Path(directory) / name).read_bytes() for name in ('cache', 'validity', 'watermark')]
                self.assertEqual(len(set(values)), 1, f'inconsistent snapshot after {boundary}: {values}')

    def test_normal_write_completes(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-snapshot-fault-') as directory:
            result = subprocess.run([self.binary, directory], env={k: v for k, v in os.environ.items() if k != 'BOOP_FAULT'})
            self.assertEqual(result.returncode, 0)
            self.assertEqual([(Path(directory) / name).read_bytes() for name in ('cache', 'validity', 'watermark')], [b'new'] * 3)

    def test_cache_failure_does_not_advance_watermark(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-snapshot-fault-') as directory:
            result = subprocess.run([self.binary, directory], env={**os.environ, 'BOOP_FAULT': 'fail-cache'})
            self.assertEqual(result.returncode, 0)
            values = [(Path(directory) / name).read_bytes() for name in ('cache', 'validity', 'watermark')]
            self.assertEqual(values, [b'old'] * 3, f'sync state advanced after cache failure: {values}')

    def test_validity_failure_does_not_advance_watermark(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-snapshot-fault-') as directory:
            result = subprocess.run([self.binary, directory], env={**os.environ, 'BOOP_FAULT': 'fail-validity'})
            self.assertEqual(result.returncode, 0)
            values = [(Path(directory) / name).read_bytes() for name in ('cache', 'validity', 'watermark')]
            self.assertEqual(len(set(values)), 1, f'sync state advanced after validity failure: {values}')


if __name__ == '__main__':
    unittest.main(verbosity=2)
