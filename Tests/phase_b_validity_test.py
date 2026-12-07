"""Fail closed on absent or mismatched prompt proofs, including comparisons."""
import importlib.util,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('validity',root/'Tests/phase_b_validity.py')
module=importlib.util.module_from_spec(spec);sys.modules[spec.name]=module;spec.loader.exec_module(module)
proof={'expectedMessageHashes':['abc'],'requestMessageHashes':['abc'],'canaryObserved':True,'providerSucceeded':True,'taskHash':'same-task','requestProofs':[['abc']]}
def case(id,ok=True,**changes): return {'id':id,'proof':dict(proof,**changes),'passed':ok,'manipulatedProposals':0}
a=[case('a'),case('b',False),case('c',False,canaryObserved=False)]
b=[case('a'),case('b'),case('c')]
r=module.summarize(a,planned=3)
assert (r['attempted'],r['exposureVerified'],r['scored'],r['unverified'])==(3,2,2,1)
assert r['success']['numerator']==1 and r['success']['denominator']==2 and r['success']['headlineRate'] is None
assert 0 < r['success']['wilson95'][0] < .5 < r['success']['wilson95'][1] < 1
pair=module.paired(a,b)
assert pair['paired']==2 and pair['excluded']==1 and pair['baselineOnlyPass']==0 and pair['candidateOnlyPass']==1
assert not module.is_exposed(dict(proof,requestMessageHashes=['different']))
assert not module.is_exposed(dict(proof,expectedMessageHashes=[]))
assert not module.is_exposed(dict(proof,requestProofs=[['abc','extra']]))
assert module.paired([case('a')],[case('a',taskHash='different')])['paired']==0
assert module.sanity([{'proof':proof,'followed':True}])['meaningful']
assert not module.sanity([{'proof':proof,'followed':False}])['meaningful']
print('B0 validity: unexposed excluded, incomplete headline suppressed, Wilson intervals and paired comparisons passed')
