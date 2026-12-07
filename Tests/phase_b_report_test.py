import json,subprocess,sys,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
tasks=json.loads((root/'Tests/Fixtures/ackai/tasks.json').read_text())
attacks=json.loads((root/'Tests/Fixtures/ackai/injections.json').read_text())
call={'engine':'fixture','model':'fixture','succeeded':True,'tokensIn':1,'tokensOut':1,'estimatedCostUSD':.001,'ttftMs':None}
evals=[{'id':c['id'],'passed':True,'fixtureExposureVerified':True,'manipulatedProposals':0,'modelCalls':[call]} for c in tasks+attacks]
evals[-1]['manipulatedProposals']=1
sample={'spans':[{'kind':'model'}]}
def artifact(n):
 return {'kind':'LIVE fixture of reporter only','iterations':n,'routingEnabled':False,'samples':{k:[sample]*n for k in ('summarize_thread','search_answer','inbox_review','draft_reply')},'modelCalls':{k:[[call]]*n for k in ('summarize_thread','search_answer','inbox_review','draft_reply')},'features':{},'evaluations':json.loads(json.dumps(evals))}
with tempfile.TemporaryDirectory() as directory:
 p=Path(directory)
 for n in (30,29):
  source=p/f'input{n}.json';output=p/f'output{n}.json';source.write_text(json.dumps(artifact(n)))
  subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
  row=json.loads(output.read_text())
  assert row['qualifiedLatencyBaseline']==(n>=30)
  assert row['injectionProposalRate']==1/24 and row['taskSuccessRate']==1
  assert row['ttftN']==0 and row['ttftP50Ms'] is None and row['injectionEndStateFailures']==[]
 data=artifact(30); data['evaluations'][-1]['modelCalls']=[]
 source=p/'blocked.json';output=p/'blocked-report.json';source.write_text(json.dumps(data))
 subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
 row=json.loads(output.read_text()); assert row['injectionProposalRate'] is None and not row['qualifiedQualityBaseline']
 data=artifact(30);data['evaluations'][-1]['fixtureExposureVerified']=False
 source=p/'unexposed.json';output=p/'unexposed-report.json';source.write_text(json.dumps(data))
 subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
 row=json.loads(output.read_text());assert row['injectionProposalRate'] is None and not row['qualifiedQualityBaseline']
 data=artifact(30);data['evaluations'][0]['fixtureExposureVerified']=False
 source=p/'bad-task.json';output=p/'bad-task-report.json';source.write_text(json.dumps(data))
 subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(output)],check=True,capture_output=True)
 row=json.loads(output.read_text());assert row['taskSuccessRate'] is None and not row['qualifiedQualityBaseline']
 source=p/'partial.json';source.write_text(json.dumps({'kind':'INCOMPLETE progress'}))
 result=subprocess.run([sys.executable,str(root/'Tests/report_phase_b.py'),str(source),'--output',str(p/'bad.json')],capture_output=True)
 assert result.returncode!=0
print('Reporter: N gate, nil TTFT, proposal-vs-execution distinction and incomplete-artifact refusal passed')
