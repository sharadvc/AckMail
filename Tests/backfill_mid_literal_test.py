"""A disconnected partial IMAP literal must not be accepted as a complete batch."""
import subprocess
import threading

import backfill_mock


with backfill_mock.Server(('127.0.0.1', 11441), backfill_mock.Handler) as server:
    server.drop_mid_literal = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        result = subprocess.run(
            ['./.build/release/AckMail', '--backfillbench'],
            capture_output=True, text=True, timeout=60,
        )
        if not getattr(server, 'did_drop_mid_literal', False):
            raise AssertionError('The test never reached the partial literal')
        if result.returncode != 1 or 'Backfill benchmark failed:' not in result.stdout:
            raise AssertionError('Truncated FETCH did not produce the expected error: ' + result.stdout + result.stderr)
        server.drop_mid_literal = False
        retry = subprocess.run(
            ['./.build/release/AckMail', '--backfillbench'],
            capture_output=True, text=True, timeout=60,
        )
        if retry.returncode != 0 or 'backfill_messages=235' not in retry.stdout:
            raise AssertionError('Backfill did not recover after reconnect: ' + retry.stdout + retry.stderr)
        print('PASS: truncated FETCH rejected; fresh backfill retrieves all 235 fixture messages')
        print('UNVERIFIED: app-level persistence and automatic retry')
    finally:
        server.shutdown()
