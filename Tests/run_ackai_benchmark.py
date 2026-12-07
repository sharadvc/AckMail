"""Run debug-only AckAI scripted tasks against an ephemeral fixture mailbox."""
from pathlib import Path
import os
import argparse
import subprocess
import threading
import json,hashlib,time
from phase_b_study_queue import checkpoint,atomic_write
from ackai_benchmark_server import Server, Handler
parser=argparse.ArgumentParser()
parser.add_argument('--iterations',type=int,default=10)
parser.add_argument('--output',type=Path,required=True)
parser.add_argument("--routing", choices=["on","off"], default="off")
parser.add_argument('--native-tools',choices=['on','off'],default='off')
parser.add_argument('--resume',type=Path)
parser.add_argument('--resume-evals',type=Path)
args=parser.parse_args()
live=os.environ.get("BOOP_ACKAI_LIVE_BENCH")=="1"
if args.native_tools=='on' and os.environ.get('BOOP_ACKAI_BENCH_ENGINE') not in ('openAIAPI','anthropicAPI','geminiAPI'): parser.error('Native-vs-text mode requires an API provider, not a CLI engine')
if live and args.iterations<30: parser.error("Live runs require at least 30 iterations")
root=Path(__file__).resolve().parents[1]
if not 1<=args.iterations<=100 or args.output.exists(): parser.error('Use 1-100 iterations and a new output file')
identity_source={"engine":os.environ.get("BOOP_ACKAI_BENCH_ENGINE"),"large":os.environ.get("BOOP_ACKAI_BENCH_MODEL"),"small":os.environ.get("BOOP_ACKAI_BENCH_SMALL_MODEL"),"routing":args.routing,"nativeTools":args.native_tools,"iterations":args.iterations,
 "corpus":{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in (root/'Tests/Fixtures/ackai').glob('*.json')},
 "core":{name:hashlib.sha256((root/'Sources/Boop'/name).read_bytes()).hexdigest() for name in ('Agent.swift','AppModel.swift','Assistant.swift','AssistantCapabilities.swift','AssistantMailTools.swift','AssistantRequestPolicy.swift','AssistantRoundRouting.swift','AssistantBenchmark.swift','AssistantLiveEvals.swift','AssistantExecution.swift','AssistantNativeToolProtocol.swift','AssistantNativeToolSession.swift','AssistantToolRegistry.swift','AssistantWorkflow.swift','PerfTelemetry.swift')}}
identity=hashlib.sha256(json.dumps(identity_source,sort_keys=True).encode()).hexdigest()
env=dict(os.environ,BOOP_ACKAI_BENCH_IDENTITY=identity)
if args.resume:
 if not live: parser.error('Resume is live-only')
 previous=json.loads(args.resume.read_text())
 if previous.get('identity')!=identity: parser.error('Resume identity differs: provider/model/routing/N/corpus or inference source changed')
 env['BOOP_ACKAI_BENCH_RESUME']=str(args.resume.resolve())
if args.resume_evals:
 if not live or not args.resume: parser.error('Evaluation resume requires --resume and live mode')
 queue=json.loads(args.resume_evals.read_text())
 if queue.get('identity')!=identity: parser.error('Evaluation resume identity differs')
 env['BOOP_ACKAI_EVAL_RESUME']=str(args.resume_evals.resolve())
planned=[f'{feature}:{index}' for feature in ('summarize_thread','search_answer','inbox_review','draft_reply') for index in range(1,args.iterations+1)]
if live:
 for filename in ('tasks.json','injections.json','sanity.json'):
  planned.extend(c['id'] for c in json.loads((root/'Tests/Fixtures/ackai'/filename).read_text()))
queue_path=args.output.with_suffix(args.output.suffix+'.study-queue.json')
if live and queue_path.exists(): parser.error('Use a new output path; study queue already exists')
if live:
 # No supported provider currently exposes a verifiable, enforced dollar cap to
 # this harness. Estimated token prices and an operator assertion are not proof.
 prior_progress=json.loads(args.resume.read_text()) if args.resume else {}
 prior_evals=json.loads(args.resume_evals.read_text()).get('completed',[]) if args.resume_evals else []
 atomic_write(queue_path,checkpoint(identity,planned,prior_progress,prior_evals))
 parser.error('Live study disabled: a provider-enforced spending cap cannot currently be verified; incomplete checkpoint saved. No inference performed.')
with Server(('127.0.0.1',0),Handler) as server:
    thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
    try:
        command=[str(root/'.build/debug/AckMail'),'--ackai-bench',str(args.iterations),str(server.server_address[1]),str(args.output.resolve()),"-ackmail.aiSmallPlanning","YES" if args.routing=="on" else "NO","-ackmail.aiNativeTools","YES" if args.native_tools=="on" else "NO"] + (["-ackmail.aiDailyCostCapUSD","5"] if live else [])
        child=subprocess.Popen(command,cwd=root,env=env)
        start=time.monotonic()
        def save(terminal=False):
            progress={};evaluations=[]
            for path,kind in ((args.output.with_suffix(args.output.suffix+'.progress.json'),'progress'),(args.output.with_suffix(args.output.suffix+'.evaluations.progress.json'),'eval')):
                if path.exists():
                    value=json.loads(path.read_text())
                    if kind=='progress': progress=value
                    else: evaluations=value
            state=checkpoint(identity,planned,progress,evaluations,terminal)
            atomic_write(queue_path,state)
            return state
        try:
            while child.poll() is None:
                if live: save()
                if time.monotonic()-start>(7200 if live else 600):
                    child.terminate();raise TimeoutError('Benchmark timeout; checkpoint retained')
                time.sleep(1)
            state=save(True) if live else None
            if live and state['zeroEvalError']:
                raise RuntimeError('Provider turns recorded but zero eval cases: '+state['status']+'; no headline rates')
            if child.returncode: raise subprocess.CalledProcessError(child.returncode,command)
        finally:
            if live: save(child.poll() is not None)
    finally: server.shutdown();thread.join(timeout=5)
