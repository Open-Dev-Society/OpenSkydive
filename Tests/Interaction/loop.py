from http.server import BaseHTTPRequestHandler,HTTPServer
import threading,json,re,subprocess,pathlib
root=pathlib.Path(__file__).parent
class Mock(BaseHTTPRequestHandler):
 def log_message(self,*args):pass
 def do_POST(self):
  data=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
  ui=data['messages'][0]['content'].split("Window data (numbered controls):")[-1].split('Previous conversation')[0]
  assert 'Temporary input check' in ui
  if self.server.index==0: kind,name,value="press",None,"invented-shortcut"
  elif self.server.index==1:
   assert "No keys were sent" in data["messages"][0]["content"]
   kind,name,value="type","TextField Search","Input check 25"
  elif self.server.index==2: kind,name,value="click","Button Play",""
  elif self.server.index==4:
   kind,name,value="answer",None,""
   value="\n".join(re.search(r"(?im)^(\d+) (?:AX)?"+target,ui)[1]+"|"+body for target,body in [("TextField Search","Start here"),("Button Play","Run the check")])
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
 subprocess.run([root/'LoopCheck',root/'InteractionCheck.app',f'http://127.0.0.1:{server.server_port}/v1'],timeout=25,check=True)
 assert server.index==5
