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
        if not getattr(server, 'did_drop_fetch_uid', False):
            raise AssertionError('The fixture never omitted the requested message')
        if result.returncode != 1 or 'Backfill benchmark failed:' not in result.stdout:
            raise AssertionError('An incomplete FETCH was not rejected: ' + result.stdout)
        server.drop_fetch_uid = None
        retry = subprocess.run(
            ['./.build/release/AckMail', '--backfillbench'],
            capture_output=True, text=True, timeout=60,
        )
        if retry.returncode != 0 or 'backfill_messages=235' not in retry.stdout:
            raise AssertionError('Backfill did not recover after reconnect: ' + retry.stdout + retry.stderr)
        print('Incomplete backfill FETCH is rejected and a fresh retry retrieves all fixture messages')
    finally:
        server.shutdown()
