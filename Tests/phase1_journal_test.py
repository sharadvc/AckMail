"""Isolated crash/recovery tests for the candidate write-ahead journal."""
from pathlib import Path
import os
import signal
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
NAMES = ('cache.bin', 'uid-validity.json', 'inbox-watermarks.json')

class JournalTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.compiler = tempfile.TemporaryDirectory(prefix='ackmail-journal-compiler-')
        cls.binary = str(Path(cls.compiler.name) / 'driver')
        subprocess.run(['swiftc', *[str(ROOT / p) for p in (
            'Sources/Boop/PrivateFileStore.swift', 'Sources/Boop/SyncSnapshotPersistence.swift',
            'Sources/Boop/SyncWriteAheadJournal.swift', 'Tests/journal_fault_driver.swift')], '-o', cls.binary], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.compiler.cleanup()

    def test_kill_after_each_write_recovers_complete_generation(self):
        for point in ('sync-snapshot.pending', *NAMES):
            with self.subTest(point=point), tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
                directory = Path(name)
                for f in NAMES: (directory / f).write_bytes(b'old')
                env = {**os.environ, 'BOOP_FAULT': 'after-' + point}
                result = subprocess.run([self.binary, 'commit', name], env=env)
                self.assertEqual(result.returncode, -signal.SIGKILL)
                clean = {k: v for k, v in os.environ.items() if k != 'BOOP_FAULT'}
                subprocess.run([self.binary, 'recover', name], env=clean, check=True)
                self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'new'] * 3)
                self.assertFalse((directory / 'sync-snapshot.pending').exists())

    def test_failure_retains_journal_for_retry(self):
        for point in NAMES:
            with self.subTest(point=point), tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
                directory = Path(name)
                for f in NAMES: (directory / f).write_bytes(b'old')
                result = subprocess.run([self.binary, 'commit', name], env={**os.environ, 'BOOP_FAULT': 'fail-' + point}, capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue((directory / 'sync-snapshot.pending').exists())
                subprocess.run([self.binary, 'recover', name], env={k: v for k, v in os.environ.items() if k != 'BOOP_FAULT'}, check=True)
                self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'new'] * 3)

    def test_corrupt_journal_never_overwrites_existing_snapshot(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
            directory = Path(name)
            for f in NAMES: (directory / f).write_bytes(b'old')
            journal = directory / 'sync-snapshot.pending'
            journal.write_bytes(b'corrupt')
            result = subprocess.run([self.binary, 'recover', name], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'old'] * 3)
            self.assertEqual(journal.read_bytes(), b'corrupt')

    def test_failed_journal_creation_keeps_original_snapshot(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
            directory = Path(name)
            for f in NAMES: (directory / f).write_bytes(b'old')
            result = subprocess.run([self.binary, 'commit', name], env={**os.environ, 'BOOP_FAULT': 'fail-sync-snapshot.pending'}, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'old'] * 3)

    def test_unreadable_pending_journal_is_never_replaced(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
            directory = Path(name)
            for f in NAMES: (directory / f).write_bytes(b'old')
            journal = directory / 'sync-snapshot.pending'
            journal.write_bytes(b'not a journal')
            result = subprocess.run([self.binary, 'commit', name], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(journal.read_bytes(), b'not a journal')
            self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'old'] * 3)

    def test_recovery_is_idempotent(self):
        with tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
            directory = Path(name)
            for f in NAMES: (directory / f).write_bytes(b'old')
            result = subprocess.run([self.binary, 'commit', name], env={**os.environ, 'BOOP_FAULT': 'after-cache.bin'})
            self.assertEqual(result.returncode, -signal.SIGKILL)
            clean = {k: v for k, v in os.environ.items() if k != 'BOOP_FAULT'}
            for _ in range(2): subprocess.run([self.binary, 'recover', name], env=clean, check=True)
            self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'new'] * 3)

    def test_recovery_can_be_interrupted_and_retried(self):
        for point in NAMES:
            with self.subTest(point=point), tempfile.TemporaryDirectory(prefix='ackmail-journal-test-') as name:
                directory = Path(name)
                for f in NAMES: (directory / f).write_bytes(b'old')
                result = subprocess.run([self.binary, 'commit', name], env={**os.environ, 'BOOP_FAULT': 'after-sync-snapshot.pending'})
                self.assertEqual(result.returncode, -signal.SIGKILL)
                result = subprocess.run([self.binary, 'recover', name], env={**os.environ, 'BOOP_FAULT': 'after-' + point})
                self.assertEqual(result.returncode, -signal.SIGKILL)
                self.assertTrue((directory / 'sync-snapshot.pending').exists())
                clean = {k: v for k, v in os.environ.items() if k != 'BOOP_FAULT'}
                subprocess.run([self.binary, 'recover', name], env=clean, check=True)
                self.assertEqual([(directory / f).read_bytes() for f in NAMES], [b'new'] * 3)

if __name__ == '__main__': unittest.main(verbosity=2)
