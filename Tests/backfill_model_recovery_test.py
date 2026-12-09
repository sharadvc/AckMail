"""Exercise retry, UI publication and durable cache after a partial IMAP FETCH."""
import subprocess
import tempfile
import threading

import backfill_mock

with backfill_mock.Server(('127.0.0.1', 0), backfill_mock.Handler) as server:
    server.drop_fetch_uid = 42
    server.drop_fetch_once = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        with tempfile.TemporaryDirectory(prefix='ackmail-model-phase0b-') as directory:
            port = str(server.server_address[1])
            result = subprocess.run(['.build/release/AckMail', '--phase0b-model-test',
                                     'backfill-recovery', port, port, directory],
                                    capture_output=True, text=True, timeout=40)
        assert getattr(server, 'did_drop_fetch_uid', False), 'Fixture did not drop a message'
        assert result.returncode == 0, result.stdout + result.stderr
        print(result.stdout.strip())
    finally:
        server.shutdown()
