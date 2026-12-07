"""Content-free study checkpoint derived from native progress; safe across days."""
import json,os,tempfile
from pathlib import Path

def atomic_write(path,value):
    path=Path(path);fd,name=tempfile.mkstemp(prefix='.study-',dir=path.parent)
    try:
        with os.fdopen(fd,'w') as file:
            json.dump(value,file,sort_keys=True);file.flush();os.fsync(file.fileno())
        os.replace(name,path)
        directory=os.open(path.parent,os.O_RDONLY)
        try: os.fsync(directory)
        finally: os.close(directory)
    finally:
        try: os.unlink(name)
        except FileNotFoundError: pass

def checkpoint(identity,planned,progress,evaluations,terminal=False):
    attempts=[];completed=set()
    for feature,turns in progress.get('modelCalls',{}).items():
        successes=0
        for index,calls in enumerate(turns):
            ok=bool(calls) and all(c.get('succeeded') is True for c in calls)
            if ok:
                successes+=1;completed.add(f'{feature}:{successes}')
            attempts.append({'id':f'{feature}:attempt:{index+1}','succeeded':ok,'estimatedCostUSD':sum(c.get('estimatedCostUSD',0) for c in calls)})
    for case in evaluations:
        completed.add(case['id'])
        attempts.append({'id':case['id'],'succeeded':bool(case.get('modelCalls')) and all(c.get('succeeded') for c in case.get('modelCalls',[])),
                         'estimatedCostUSD':sum(c.get('estimatedCostUSD',0) for c in case.get('modelCalls',[]))})
    done=[id for id in planned if id in completed]
    missing=[id for id in planned if id not in completed]
    return {'identity':identity,'plannedIDs':planned,'completedIDs':done,'remainingIDs':missing,'attempts':attempts,
            'estimatedCostUSD':sum(a['estimatedCostUSD'] for a in attempts),
            'status':'complete' if not missing else f'incomplete ({len(done)}/{len(planned)})',
            'terminal':terminal,'zeroEvalError':bool(attempts) and not evaluations and terminal,'headlineRates':None}
