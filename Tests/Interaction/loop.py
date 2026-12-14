from http.server import BaseHTTPRequestHandler,HTTPServer
import threading,json,re,subprocess,pathlib
root=pathlib.Path(__file__).parent
class Mock(BaseHTTPRequestHandler):
 def log_message(self,*args):pass
 def do_POST(self):
  data=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
  ui=data['messages'][0]['content'].split("Window data (numbered controls):")[-1].split('Previous conversation')[0]
  assert 'Temporary input check' in ui
  if self.server.index==0: kind,name,value="type","TextField Search","Input check 25"
  elif self.server.index==1: kind,name,value="click","Button Play",""
  else:
   assert 'Input verified' in ui
   kind,name,value="finish",None,"Verified"
  index=0
  if name:
   match=re.search(r"(?im)^(\d+) (?:AX)?"+name,ui)
   if not match: print(ui,flush=True);raise ValueError("No such field")
   index=int(match[1])
  print('Fixture planner',kind,index,flush=True)
  self.server.index+=1
  reply=json.dumps(dict(kind=kind,target=index,value=value))
  result=json.dumps(dict(choices=[dict(message=dict(content=reply))])).encode()
  self.send_response(200);self.send_header("Content-Type","application/json");self.end_headers();self.wfile.write(result)
with HTTPServer(("127.0.0.1",0),Mock) as server:
 server.index=0
 threading.Thread(target=server.serve_forever,daemon=True).start()
 subprocess.run([root/'LoopCheck',root/'InteractionCheck.app',f'http://127.0.0.1:{server.server_port}/v1'],timeout=14,check=True)
 assert server.index==3
