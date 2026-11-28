"""Loopback-only backfill benchmark; counts commands sent to the existing fixture."""
import collections
import os
import time
import socket
import subprocess
import threading
import backfill_mock

delay_ms = float(os.environ.get("AM_BENCH_COMMAND_DELAY_MS", "0"))
counts = collections.Counter()
lock = threading.Lock()

class Reader:
    def __init__(self, source): self.source = source
    def __iter__(self): return self
    def __next__(self):
        raw = self.source.readline()
        if not raw: raise StopIteration
        command = raw.decode(errors='replace').rstrip().partition(' ')[2].upper()
        if delay_ms > 0: time.sleep(delay_ms / 1000)
        with lock:
            if command.startswith('UID SEARCH ALL'): counts['uid_search_all'] += 1
            elif command.startswith('UID FETCH'): counts['uid_fetch'] += 1
            elif command.startswith('EXAMINE'): counts['examine'] += 1
        return raw
    def __getattr__(self, name): return getattr(self.source, name)

class Handler(backfill_mock.Handler):
    def setup(self):
        super().setup()
        self.rfile = Reader(self.rfile)
        with lock: counts['connections'] += 1

with backfill_mock.Server(('127.0.0.1', 11441), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        subprocess.run(['./.build/release/AckMail', '--backfillbench'], check=True)
        with lock: print(f'fixture_delay_per_command_ms={delay_ms:g} ' + ' '.join(f'{key}={counts[key]}' for key in ('connections', 'examine', 'uid_search_all', 'uid_fetch')), flush=True)
    finally:
        server.shutdown()
