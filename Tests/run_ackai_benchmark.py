"""Run debug-only AckAI scripted tasks against an ephemeral fixture mailbox."""
from pathlib import Path
import os
import argparse
import subprocess
import threading
import json,hashlib
from ackai_benchmark_server import Server, Handler
parser=argparse.ArgumentParser()
parser.add_argument('--iterations',type=int,default=10)
parser.add_argument('--output',type=Path,required=True)
parser.add_argument("--routing", choices=["on","off"], default="off")
parser.add_argument('--resume',type=Path)
args=parser.parse_args()
live=os.environ.get("BOOP_ACKAI_LIVE_BENCH")=="1"
if live and args.iterations<30: parser.error("Live runs require at least 30 iterations")
root=Path(__file__).resolve().parents[1]
if not 1<=args.iterations<=100 or args.output.exists(): parser.error('Use 1-100 iterations and a new output file')
identity_source={"engine":os.environ.get("BOOP_ACKAI_BENCH_ENGINE"),"large":os.environ.get("BOOP_ACKAI_BENCH_MODEL"),"small":os.environ.get("BOOP_ACKAI_BENCH_SMALL_MODEL"),"routing":args.routing,"iterations":args.iterations,
 "corpus":{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in (root/'Tests/Fixtures/ackai').glob('*.json')},
 "core":{name:hashlib.sha256((root/'Sources/Boop'/name).read_bytes()).hexdigest() for name in ('Agent.swift','AppModel.swift','Assistant.swift','AssistantCapabilities.swift','AssistantMailTools.swift','AssistantRequestPolicy.swift','AssistantRoundRouting.swift')}}
identity=hashlib.sha256(json.dumps(identity_source,sort_keys=True).encode()).hexdigest()
env=dict(os.environ,BOOP_ACKAI_BENCH_IDENTITY=identity)
if args.resume:
 if not live: parser.error('Resume is live-only')
 previous=json.loads(args.resume.read_text())
 if previous.get('identity')!=identity: parser.error('Resume identity differs: provider/model/routing/N/corpus or inference source changed')
 env['BOOP_ACKAI_BENCH_RESUME']=str(args.resume.resolve())
with Server(('127.0.0.1',0),Handler) as server:
    thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
    try:
        subprocess.run([str(root/'.build/debug/AckMail'),'--ackai-bench',str(args.iterations),str(server.server_address[1]),str(args.output.resolve()),"-ackmail.aiSmallPlanning","YES" if args.routing=="on" else "NO"] + (["-ackmail.aiDailyCostCapUSD","5"] if live else []),cwd=root,env=env,check=True,timeout=7200 if live else 600)
    finally: server.shutdown();thread.join(timeout=5)
