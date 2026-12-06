"""Actual native tools against a disposable server with one unavailable body."""
from pathlib import Path
import subprocess, sys, threading
from ackai_benchmark_server import Server, Handler
root=Path(__file__).resolve().parents[1]
with Server(('127.0.0.1',0),Handler) as server:
    server.message_count=3
    server.failed_body_uids={2}
    server.large_body_uids={3}
    server.failed_mailboxes={"Unavailable"}
    threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        subprocess.run([str(root/(sys.argv[1] if len(sys.argv)>1 else '.build/debug/AckMail')),'--assistantoutcometest',str(server.server_address[1])],check=True,timeout=90)
    finally: server.shutdown()
