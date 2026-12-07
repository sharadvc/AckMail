from phase_b_study_queue import checkpoint,atomic_write
import json,tempfile
from pathlib import Path
planned=['search:1','search:2','eval-a']
progress={'modelCalls':{'search':[[{'succeeded':True,'estimatedCostUSD':.1}],[{'succeeded':False,'estimatedCostUSD':.03}]]}}
a=checkpoint('id',planned,progress,[],True)
assert a['status']=='incomplete (1/3)' and a['zeroEvalError'] and a['headlineRates'] is None
assert a['remainingIDs']==['search:2','eval-a'] and abs(a['estimatedCostUSD']-.13)<1e-9
progress['modelCalls']['search'].append([{'succeeded':True,'estimatedCostUSD':.2}])
b=checkpoint('id',planned,progress,[{'id':'eval-a','modelCalls':[{'succeeded':True,'estimatedCostUSD':.4}]}],True)
assert b['status']=='complete' and not b['zeroEvalError'] and len(b['attempts'])==4
with tempfile.TemporaryDirectory() as directory:
 p=Path(directory)/'queue.json';atomic_write(p,a);atomic_write(p,b)
 assert json.loads(p.read_text())==b and len(list(Path(directory).iterdir()))==1
print('Study queue: daily-stop checkpoint, costs including failures, zero-eval error and durable resume ledger passed')
