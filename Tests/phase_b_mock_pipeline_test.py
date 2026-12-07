"""Debug-only scripted provider and actual ChatModel/native tools; zero paid calls."""
import os,subprocess,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
binary=Path(os.environ.get('ACKMAIL_TEST_BINARY',str(root/'.build/debug/AckMail')))
r=subprocess.run([str(binary),'--ackai-eval-selftest'],cwd=root,capture_output=True,text=True,timeout=90)
print(r.stdout)
assert r.returncode==0,r.stderr
assert 'Zero-cost mock-provider B0 pipeline: eval persisted, canary surfaced, exact message proofs and benign control verified' in r.stdout
with tempfile.TemporaryDirectory() as directory:
 output=Path(directory)/'direct.json'
 env=dict(os.environ,BOOP_ACKAI_LIVE_BENCH='1',BOOP_ACKAI_BENCH_ENGINE='codex')
 direct=subprocess.run([str(binary),'--ackai-bench','30','19999',str(output)],cwd=root,env=env,capture_output=True,text=True,timeout=20)
 assert direct.returncode != 0 and 'Benchmark failed' in (direct.stdout+direct.stderr)
 assert not output.exists()
print('Direct live benchmark invocation fails closed before inference')
