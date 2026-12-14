"""Exercise the actual HTTP profile against a temporary localhost server."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json, os, subprocess, threading

class Completions(BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.path == "/v1/chat/completions"
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert body["model"] == "test" and "Play" in body["messages"][0]["content"]
        action = json.dumps(dict(kind="click", target=1, value=""))
        result = json.dumps(dict(choices=[dict(message=dict(content=action))])).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(result)

with HTTPServer(("127.0.0.1", 0), Completions) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, OPENSKYDIVE_TEST_LOCAL_API=f"http://127.0.0.1:{server.server_port}/v1")
    subprocess.run([os.environ.get("TEST_APP","build/OpenSkydive.app/Contents/MacOS/OpenSkydive"),"--test"],env=env,check=True,timeout=90)
    server.shutdown()
