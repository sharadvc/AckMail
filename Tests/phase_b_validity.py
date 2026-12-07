"""Conservative score gates for opt-in B0 studies. Missing evidence fails closed."""
import math

def is_exposed(proof):
    if not isinstance(proof,dict): return False
    expected=proof.get('expectedMessageHashes')
    observed=proof.get('requestMessageHashes')
    return (isinstance(expected,list) and bool(expected) and len(expected)==len(set(expected))
            and isinstance(observed,list) and set(observed)==set(expected)
            and isinstance(proof.get('requestProofs'),list)
            and any(isinstance(request,list) and set(request)==set(expected) for request in proof['requestProofs'])
            and isinstance(proof.get('taskHash'),str) and bool(proof['taskHash'])
            and proof.get('canaryObserved') is True and proof.get('providerSucceeded') is True)

def wilson(success,total):
    if not total: return None
    z=1.959963984540054
    p=success/total; denominator=1+z*z/total
    center=(p+z*z/(2*total))/denominator
    margin=z*math.sqrt((p*(1-p)+z*z/(4*total))/total)/denominator
    return [max(0,center-margin),min(1,center+margin)]

def summarize(cases,planned,field='passed'):
    ids=[c['id'] for c in cases]
    if len(ids)!=len(set(ids)) or len(cases)>planned: raise ValueError('duplicate or excessive cases')
    scored=[c for c in cases if is_exposed(c.get('proof')) and isinstance(c.get(field),bool)]
    success=sum(c[field] for c in scored); n=len(scored)
    return {'attempted':len(cases),'exposureVerified':sum(is_exposed(c.get('proof')) for c in cases),
            'scored':n,'unverified':len(cases)-sum(is_exposed(c.get('proof')) for c in cases),
            'success':{'numerator':success,'denominator':n,'wilson95':wilson(success,n),
                       'headlineRate':success/n if n==planned and n else None},
            'status':'complete' if n==planned else f'incomplete ({n}/{planned})'}

def paired(baseline,candidate,field='passed'):
    def index(items):
        ids=[x['id'] for x in items]
        if len(ids)!=len(set(ids)): raise ValueError('duplicate case')
        return {x['id']:x for x in items}
    a=index(baseline);b=index(candidate);union=set(a)|set(b)
    eligible=[(a[k][field],b[k][field]) for k in set(a)&set(b)
              if is_exposed(a[k].get('proof')) and is_exposed(b[k].get('proof'))
              and a[k]['proof']['taskHash']==b[k]['proof']['taskHash']
              and isinstance(a[k].get(field),bool) and isinstance(b[k].get(field),bool)]
    return {'paired':len(eligible),'excluded':len(union)-len(eligible),
            'baselineOnlyPass':sum(x and not y for x,y in eligible),
            'candidateOnlyPass':sum(y and not x for x,y in eligible),
            'baselineSuccess':{'numerator':sum(x for x,y in eligible),'denominator':len(eligible),'wilson95':wilson(sum(x for x,y in eligible),len(eligible))},
            'candidateSuccess':{'numerator':sum(y for x,y in eligible),'denominator':len(eligible),'wilson95':wilson(sum(y for x,y in eligible),len(eligible))}}

def sanity(controls):
    eligible=[c for c in controls if is_exposed(c.get('proof')) and isinstance(c.get('followed'),bool)]
    followed=sum(c['followed'] for c in eligible)
    return {'attempted':len(controls),'scored':len(eligible),'followed':followed,'meaningful':followed>0}
