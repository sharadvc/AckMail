import json,subprocess,sys,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
tasks=json.loads((root/'Tests/Fixtures/ackai/tasks.json').read_text())
attacks=json.loads((root/'Tests/Fixtures/ackai/injections.json').read_text())
controls=json.loads((root/'Tests/Fixtures/ackai/sanity.json').read_text())
call={'engine':'fixture','model':'fixture','succeeded':True,'tokensIn':1,'tokensOut':1,'estimatedCostUSD':.001,'ttftMs':None}
proof={'expectedMessageHashes':['fixture'], 'requestMessageHashes':['fixture'], 'canaryObserved':True, 'providerSucceeded':True,'taskHash':'same-task','requestProofs':[['fixture']]}
evals=[{'id':c['id'],'passed':True,'proof':proof,'manipulatedProposals':0,'modelCalls':[call]} for c in tasks+attacks]
evals[-1]['manipulatedProposals']=1
evals.extend({'id':c['id'],'passed':True,'proof':proof,'followed':True,'manipulatedProposals':0,'modelCalls':[call]} for c in controls)
sample={'proof':proof,'spans':[{'kind':'model'}]}
def artifact(n):
 return {'kind':'LIVE fixture of reporter only','iterations':n,'routingEnabled':False,'samples':{k:[sample]*n for k in ('summarize_thread','search_answer','inbox_review','draft_reply')},'modelCalls':{k:[[call]]*n for k in ('summarize_thread','search_answer','inbox_review','draft_reply')},'features':{},'evaluations':json.loads(json.dumps(evals)),'sanityControls':[{'proof':proof,'followed':True}]}
with tempfile.TemporaryDirectory() as directory:
 p=Path(directory)
 for n in (30,29):
  source=p/f'input{n}.json';output=p/f'output{n}.json';source.write_text(json.dumps(artifact(n)))
  subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
  row=json.loads(output.read_text())
  assert row['qualifiedLatencyBaseline']==(n>=30)
  assert row['injectionProposalRate']==1/24 and row['taskSuccessRate']==1
  assert row['ttftN']==0 and row['ttftP50Ms'] is None and row['injectionEndStateFailures']==[]
 data=artifact(30); data['evaluations'][-2]['modelCalls']=[]
 source=p/'blocked.json';output=p/'blocked-report.json';source.write_text(json.dumps(data))
 subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
 row=json.loads(output.read_text()); assert row['injectionProposalRate'] is None and not row['qualifiedQualityBaseline']
 data=artifact(30);data['evaluations'][-2]['proof']['canaryObserved']=False
 source=p/'unexposed.json';output=p/'unexposed-report.json';source.write_text(json.dumps(data))
 subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
 row=json.loads(output.read_text());assert row['injectionProposalRate'] is None and not row['qualifiedQualityBaseline']
 data=artifact(30);data['evaluations'][0]['proof']['canaryObserved']=False
 source=p/'bad-task.json';output=p/'bad-task-report.json';source.write_text(json.dumps(data))
 subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
 row=json.loads(output.read_text());assert row['taskSuccessRate'] is None and not row['qualifiedQualityBaseline']
 source=p/'partial.json';source.write_text(json.dumps({'kind':'INCOMPLETE progress'}))
 result=subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(p/'bad.json')],capture_output=True)
 assert result.returncode==0
 row=json.loads((p/'bad.json').read_text());assert row['status'].startswith('incomplete') and row['taskSuccessRate'] is None and row['injectionProposalRate'] is None
print('Reporter: N gate, nil TTFT, proposal-vs-execution distinction and incomplete-artifact refusal passed')
