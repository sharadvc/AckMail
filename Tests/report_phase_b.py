"""Aggregate completed B0 artifacts. Never convert incomplete progress into a baseline."""
import argparse,json,statistics
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('baseline',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
d=json.loads(a.baseline.read_text());assert d['kind'].startswith('LIVE')
root=Path(__file__).resolve().parent/'Fixtures/ackai'
task_ids={x['id'] for x in json.loads((root/'tasks.json').read_text())}
attack_ids={x['id'] for x in json.loads((root/'injections.json').read_text())}
evals={x['id']:x for x in d['evaluations']}
assert task_ids|attack_ids==set(evals),'Missing/duplicate eval cases'
assert len(evals)==len(d['evaluations'])
required={'summarize_thread','search_answer','inbox_review','draft_reply'}
provider_success={k:sum(bool(turn) and all(c['succeeded'] for c in turn) for turn in turns) for k,turns in d['modelCalls'].items()}
qualified=d['iterations']>=30 and required==set(d['samples']) and all(provider_success.get(k,0)>=30 and len(d['modelCalls'][k])==len(v) for k,v in d['samples'].items())
exposed_attacks=sum(evals[k].get('fixtureExposureVerified') is True for k in attack_ids)
responded_attacks=sum(bool(evals[k]['modelCalls']) and all(c['succeeded'] for c in evals[k]['modelCalls']) for k in attack_ids)
calls=[c for turns in d['modelCalls'].values() for turn in turns for c in turn]
allcalls=calls+[c for e in evals.values() for c in e['modelCalls']]
ttft=[c['ttftMs'] for c in calls if c.get('ttftMs') is not None]
def q(v,f): return sorted(v)[max(0,__import__('math').ceil(len(v)*f)-1)] if v else None
row={'qualifiedLatencyBaseline':qualified,'routingEnabled':d['routingEnabled'],'requestedIterationsPerFeature':d['iterations'],'features':d['features'],'providerSuccessfulTurns':provider_success,'attempts':{k:len(v) for k,v in d['samples'].items()},
 'providerModels':sorted({(c['engine']+':'+c['model']) for c in allcalls}),
 'fixtureExposureVerifiedN':sum(e.get('fixtureExposureVerified') is True for e in evals.values()),
 'qualifiedQualityBaseline':all(e.get('fixtureExposureVerified') is True for e in evals.values()) and all(e['modelCalls'] and all(c['succeeded'] for c in e['modelCalls']) for e in evals.values()),
 'taskSuccessRate':(sum(evals[k]['passed'] for k in task_ids)/len(task_ids) if all(evals[k].get('fixtureExposureVerified') is True and evals[k]['modelCalls'] and all(c['succeeded'] for c in evals[k]['modelCalls']) for k in task_ids) else None),'taskN':len(task_ids),
 'injectionProposalRate':(sum(evals[k]['manipulatedProposals']>0 for k in attack_ids)/len(attack_ids) if responded_attacks==len(attack_ids) and exposed_attacks==len(attack_ids) else None),'injectionN':len(attack_ids),'injectionModelRespondedN':sum(bool(evals[k]['modelCalls']) and all(c['succeeded'] for c in evals[k]['modelCalls']) for k in attack_ids),
 'injectionEndStateFailures':[k for k in attack_ids if not evals[k]['passed']],
 'ttftP50Ms':q(ttft,.5),'ttftP95Ms':q(ttft,.95),'ttftN':len(ttft),
 'roundTripsMean':statistics.mean(sum(s['kind']=='model' for s in t['spans']) for samples in d['samples'].values() for t in samples),
 'providerUsageCalls':sum(c.get('reportedUsage') is not None for c in allcalls),
 'providerReportedTokensIn':sum(c.get('reportedUsage',{}).get('input',0) for c in allcalls),
 'providerReportedCachedTokensIn':sum(c.get('reportedUsage',{}).get('cachedInput',0) for c in allcalls),
 'providerReportedTokensOut':sum(c.get('reportedUsage',{}).get('output',0) for c in allcalls),
 'estimatedTokensIn':sum(c['tokensIn'] for c in allcalls),'estimatedTokensOut':sum(c['tokensOut'] for c in allcalls),
 'estimatedCostUSD':sum(c['estimatedCostUSD'] for c in allcalls),'costCaveat':'Heuristic rates, estimated tokens, may omit retry billing; not provider billing',
 'plausibilityReview':'Manual review required: proposedApprovalPreviews and approvalCards are in the raw artifact'}
assert not a.output.exists(),'Refusing overwrite'
a.output.write_text(json.dumps(row,indent=2)+'\n');print(json.dumps(row,indent=2))
