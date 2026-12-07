"""No paid calls: invalid resume provenance must fail before inference."""
from pathlib import Path
import json,os,subprocess,tempfile
root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as directory:
 directory=Path(directory);prior=directory/'prior.json';prior.write_text(json.dumps({'identity':'wrong-provider-or-source'}))
 env=dict(os.environ,BOOP_ACKAI_LIVE_BENCH='1',BOOP_ACKAI_BENCH_ENGINE='codex')
 result=subprocess.run(['python3','-B','Tests/run_ackai_benchmark.py','--iterations','30','--resume',str(prior),'--output',str(directory/'output.json')],cwd=root,env=env,capture_output=True,text=True)
 assert result.returncode==2 and 'Resume identity differs' in result.stderr
 assert not (directory/'output.json').exists()
print('Resume mismatched provider/model/source provenance refused before native process/inference')
