from estimate_ackai_cost import estimate
c={'description':'fixture','tokensPerTask':{'input':1000,'output':100},'retryReserve':0,'providers':{'fixture':{'modes':{'a':'model'},'pricesPerMillion':{'model':{'input':2,'output':10}}}}}
r=estimate(c,100,['a'],['fixture'],.1)
assert abs(r['projectedUSD']-.3)<1e-9 and r['days']==4
c['providers']['fixture']['pricesPerMillion']['model']['input']=4
assert abs(estimate(c,100,['a'],['fixture'],.1)['projectedUSD']-.5)<1e-9
assert estimate(c,1,['a'],['fixture'],.001)['days'] is None
try: estimate(c,100,['unsupported'],['fixture'],1);raise AssertionError('Unsupported mode accepted')
except KeyError: pass
print('Cost estimator: configured prices, matrix multiplication, days and unsupported mode rejection passed')
