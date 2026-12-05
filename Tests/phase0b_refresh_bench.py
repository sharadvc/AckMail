"""Headless normal refresh with a known high UID; no AppModel/backfill/UI timing."""
import json
import resource
import subprocess
import threading
import time

from phase0b_old_flag_test import Handler, Server

for count in (50_000, 200_000):
    with Server(('127.0.0.1', 0), Handler) as server:
        server.count = count
        server.commands = []
        server.bytes_sent = server.bytes_received = 0
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            before = resource.getrusage(resource.RUSAGE_CHILDREN)
            started = time.perf_counter()
            result = subprocess.run(['.build/release/AckMail', '--phase0b-old-flag', str(server.server_address[1]), str(count)], capture_output=True, text=True, timeout=30)
            elapsed = (time.perf_counter() - started) * 1000
            after = resource.getrusage(resource.RUSAGE_CHILDREN)
            if result.returncode != 0 or 'normal refresh returned the changed old flags' not in result.stdout:
                raise RuntimeError('Refresh did not reconcile old flags: ' + result.stdout + result.stderr)
        finally:
            server.shutdown()
            thread.join()
        print(json.dumps({'kind': 'headless subprocess, normal refresh only', 'messages': count,
                          'wall_ms_including_process_start': round(elapsed, 2),
                          'cpu_ms_including_process_start': round(((after.ru_utime + after.ru_stime) - (before.ru_utime + before.ru_stime)) * 1000, 2),
                          'commands_excluding_logout': len([c for c in server.commands if c != 'LOGOUT']),
                          'response_bytes': server.bytes_sent, 'request_bytes_including_logout': server.bytes_received}))
