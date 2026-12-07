"""Offline estimator. All price, token and cap inputs come from configuration/CLI."""
import argparse,json,math
from decimal import Decimal
from pathlib import Path

def estimate(config,tasks,modes,providers,cap):
    if tasks<=0 or not math.isfinite(cap) or cap<=0: raise ValueError('Positive task count and cap required')
    tokens=config['tokensPerTask'];reserve=config['retryReserve']
    if not math.isfinite(reserve) or reserve<0: raise ValueError('Invalid retry reserve')
    rows=[]; task_costs=[]
    for provider in providers:
        settings=config['providers'][provider]
        for mode in modes:
            model=settings['modes'][mode];prices=settings['pricesPerMillion'][model]
            values=[tokens['input'],tokens['output'],prices['input'],prices['output']]
            if any(not isinstance(x,(float,int)) or not math.isfinite(x) or x<0 for x in values): raise ValueError('Invalid token/price input')
            cost=tasks*(tokens['input']*prices['input']+tokens['output']*prices['output'])/1000000
            rows.append({'provider':provider,'mode':mode,'model':model,'tasks':tasks,'projectedUSD':cost*(1+reserve)})
            unit=(Decimal(str(tokens['input']))*Decimal(str(prices['input']))+Decimal(str(tokens['output']))*Decimal(str(prices['output'])))* (1+Decimal(str(reserve)))/Decimal(1000000)
            task_costs.extend([unit]*tasks)
    total=sum(r['projectedUSD'] for r in rows)
    limit=Decimal(str(cap)); days=0; spent=Decimal(0)
    if any(cost>limit for cost in task_costs): days=None
    else:
        for cost in task_costs:
            if not days or spent+cost>limit: days+=1; spent=Decimal(0)
            spent+=cost
    return {'rows':rows,'projectedUSD':total,'dailyCapUSD':cap,'days':days,'caveat':config['description']}

def main():
    p=argparse.ArgumentParser();p.add_argument('--config',type=Path,required=True);p.add_argument('--tasks',type=int);p.add_argument('--modes',nargs='+');p.add_argument('--providers',nargs='+');p.add_argument('--cap',type=float)
    args=p.parse_args();c=json.loads(args.config.read_text())
    print(json.dumps(estimate(c,args.tasks or c['taskCount'],args.modes or c['defaultModes'],args.providers or [c['defaultProvider']],args.cap if args.cap is not None else c['dailyCapUSD']),indent=2))
if __name__=='__main__': main()
