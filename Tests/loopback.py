"""Exercise the actual HTTP profile against a temporary localhost server."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json, os, subprocess, threading

class Completions(BaseHTTPRequestHandler):
    def do_GET(self):
        page = b"""<!doctype html><title>Local feed</title>
        <button onclick="this.textContent='Explored'">Explore</button>
        <textarea aria-label="Prompt" oninput="if(this.value==='Blue sky!')document.querySelector('h2').textContent='Draft ready'"></textarea>
        <button aria-pressed="false" onclick="this.setAttribute('aria-pressed','true');this.textContent='Unlike'">Like</button>
        <button onclick="this.textContent='Wrong selection'">Play video Pine</button>
        <button onclick="this.textContent='Now playing Ocean'">Play video Ocean</button>
        <h2>Waiting</h2>
        <div style="position:absolute;top:112vh;height:120vh">
        <button>Like</button><button>Play video Hidden</button></div>"""
        if self.path == "/v1/posts":
            page = b"""<!doctype html><title>Local posts</title>
            <article><div data-post-text>Art and science</div>
            <button onclick="document.body.innerText='Wrong selection'">Like</button></article>
            <article style="position:absolute;top:185vh;height:120vh">
            <div data-post-text>First post about agents</div>
            <button aria-pressed="false" onclick="this.setAttribute('aria-pressed','true');this.textContent='Unlike'">0 Likes. Like</button></article>"""
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(page)

    def do_POST(self):
        assert self.path == "/v1/chat/completions"
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert body["model"] == "test" and "Play" in body["messages"][0]["content"]
        prompt = body["messages"][0]["content"]
        ranking = "Choose one visible video" in prompt
        if ranking:
            assert "Play video Ocean" in prompt and "Play video Hidden" not in prompt
        action = json.dumps(dict(kind="click", target=2 if ranking else 1, value=""))
        result = json.dumps(dict(choices=[dict(message=dict(content=action))])).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(result)

with ThreadingHTTPServer(("127.0.0.1", 0), Completions) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, OPENSKYDIVE_TEST_LOCAL_API=f"http://127.0.0.1:{server.server_port}/v1")
    subprocess.run([os.environ.get("TEST_APP","build/OpenSkydive.app/Contents/MacOS/OpenSkydive"),"--test"],env=env,check=True,timeout=90)
    server.shutdown()
