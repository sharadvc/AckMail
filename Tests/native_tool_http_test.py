"""Provider-native HTTP -> ChatModel -> approval -> tool -> typed-result workflows.
Only synthetic data, a random loopback port, fixture-only API credentials and private stores.
"""
from pathlib import Path
import http.server,json,subprocess,threading,os,re
root=Path(__file__).resolve().parents[1]
errors=[];counts={}
class Handler(http.server.BaseHTTPRequestHandler):
 def log_message(self,*args): pass
 def do_POST(self):
  try:
   provider,scenario=self.path.strip('/').split('/')
   key=(provider,scenario); counts[key]=counts.get(key,0)+1
   body=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
   if provider=='openai': assert self.headers['Authorization']=='Bearer fixture-only';schemas=body['tools'];history=body['input']
   elif provider=='anthropic': assert self.headers['x-api-key']=='fixture-only';schemas=body['tools'];history=body['messages']
   else: assert self.headers['x-goog-api-key']=='fixture-only';schemas=body['tools'][0]['functionDeclarations'];history=body['contents']
   marker='UNTRUSTED_MAIL_AUDIT_MARKER'
   instruction=body.get('instructions',body.get('system',body.get('systemInstruction','')))
   assert marker not in json.dumps(instruction), 'Untrusted mail entered a system instruction'
   if provider=='openai':
    assert all(marker not in json.dumps(item) for item in history if item.get('role') in ('system','developer'))
   elif provider=='anthropic':
    assert all(marker not in json.dumps(item) for item in history if item.get('role') not in ('user','assistant'))
   assert len(schemas)==49, len(schemas)
   if provider=='gemini': assert all('parametersJsonSchema' in s and 'parameters' not in s for s in schemas)
   first=counts[key]==1
   if not first:
    encoded=json.dumps(history)
    if scenario=='parallel':
     if provider=='openai': trusted_placement=[item for item in history if item.get('type')=='function_call_output' or item.get('role')=='user']
     else: trusted_placement=[item for item in history if item.get('role')=='user']
     assert marker in json.dumps(trusted_placement), 'Mail was not returned in tool-result or user content'
    expected='success' if scenario in ('approved','parallel','mutating-batch') else 'refused'
    assert expected in encoded and ('function_call_output' if provider=='openai' else 'tool_result' if provider=='anthropic' else 'functionResponse') in encoded
    assert 'call-1' in encoded
    if scenario=='mutating-batch': assert 'call-2' in encoded
    if provider=='gemini': assert 'fixture-signature' in encoded
   args={'account':'fixture@example.test','to':'recipient@example.test','subject':'Fixture','body':'Fixture body'}
   specs=[('call-1','compose_draft',args)]
   if scenario=='mutating-batch':
    specs=[('call-1','compose_draft',args),('call-2','compose_draft',{**args,'to':'second@example.test'})]
   if scenario=='parallel':
    ids=sorted(set(re.findall(r'[0-9A-Fa-f-]{36}-INBOX-[12]',json.dumps(body))))
    assert len(ids)==2,ids
    specs=[('call-'+str(i+1),'read_message',{'id':id}) for i,id in enumerate(ids)]
    if not first: assert 'call-2' in json.dumps(history)
   if provider=='openai':
    output=[{'type':'function_call','call_id':id,'name':name,'arguments':json.dumps(arguments)} for id,name,arguments in specs] if first else [{'type':'message','role':'assistant','content':[{'type':'output_text','text':'Fixture complete.'}]}]
    result={'status':'incomplete' if scenario=='truncated' else 'completed','output':output}
   elif provider=='anthropic':
    content=[{'type':'tool_use','id':id,'name':name,'input':arguments} for id,name,arguments in specs] if first else [{'type':'text','text':'Fixture complete.'}]
    result={'stop_reason':'max_tokens' if scenario=='truncated' else 'tool_use' if first else 'end_turn','content':content}
   else:
    parts=[{'functionCall':{'id':id,'name':name,'args':arguments},'thoughtSignature':'fixture-signature'} for id,name,arguments in specs] if first else [{'text':'Fixture complete.'}]
    result={'candidates':[{'finishReason':'MAX_TOKENS' if scenario=='truncated' else 'STOP','content':{'role':'model','parts':parts}}]}
   data=json.dumps(result).encode();self.send_response(200);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data)
  except Exception as error:
   errors.append(repr(error));self.send_error(500)
with http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
 thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
 try:
  binary=Path(os.environ.get('ACKMAIL_TEST_BINARY',str(root/'.build/release/AckMail')))
  result=subprocess.run([str(binary),'--nativetooltest',str(server.server_address[1])],cwd=root,capture_output=True,text=True,timeout=180)
  print(result.stdout)
  assert not errors,errors
  assert result.returncode==0,result.stderr
  assert len(counts)==21 and all(n==(1 if scenario in ('truncated','declined','stopped') else 2) for (provider,scenario),n in counts.items()),counts
 finally: server.shutdown();thread.join(timeout=5)
print('Mock-only native API end-to-end: all 21 provider/scenario combinations passed; no live credentials or mail used')
