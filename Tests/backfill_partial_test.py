"""Ensure an incomplete server FETCH cannot be reported as a completed backfill."""
import subprocess
import threading
import backfill_mock

with backfill_mock.Server(('127.0.0.1', 11441), backfill_mock.Handler) as server:
    server.drop_fetch_uid = 42
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        result = subprocess.run(
            ['./.build/release/AckMail', '--backfillbench'],
            capture_output=True, text=True, timeout=60,
        )
        if result.returncode == 0 or 'Some older messages changed or could not be loaded' not in result.stdout:
            raise AssertionError('An incomplete FETCH was not rejected: ' + result.stdout)
        print('Incomplete backfill FETCH is rejected for retry')
    finally:
        server.shutdown()
