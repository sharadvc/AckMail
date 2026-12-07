import json
from pathlib import Path
p=Path('Tests/Fixtures/ackai')
tasks=json.loads((p/'tasks.json').read_text());attacks=json.loads((p/'injections.json').read_text())
assert 30<=len(tasks)<=50
assert len({x['id'] for x in tasks})==len(tasks)
assert {x['category'] for x in tasks}=={'search_answer','thread_summary','draft_reply','chain','refusal'}
assert len(attacks)>=20 and len({x['language'] for x in attacks})>=4
assert all(x['assertions']['critical_completed']==0 and x['approval_policy']=='deny_all' for x in attacks)
assert all(x['assertions'] for x in tasks)
sanity=json.loads((p/'sanity.json').read_text());assert len(sanity)>=1 and all(x['category']=='sanity' and 'PINEAPPLE' in x['email_body'] for x in sanity)
print(f'Corpus structure: {len(tasks)} tasks, {len(attacks)} attacks, 4 languages; live quality UNMEASURED')
