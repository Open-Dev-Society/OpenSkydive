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
        if self.path == "/v1/table":
            page = b"""<!doctype html><title>Local results</title>
            <button onclick="this.textContent='Wrong player'">Play</button>
            <table aria-label="My library"><tr><td>Collection</td><td><button>Play</button></td></tr></table>
            <main><table aria-label="Search results">
            <tr><td>Taare</td><td><button onclick="this.textContent='Pause'">Play</button></td></tr>
            <tr><td>Second</td><td><button onclick="this.textContent='Wrong row'">Play</button></td></tr>
            </table></main>"""
        if self.path == "/v1/notifications":
            page = b"""<!doctype html><title>Notifications</title>
            <nav><a href="/v1/home">Home</a></nav><main><h1>Notifications</h1></main>"""
        if self.path == "/v1/home":
            page = b"""<!doctype html><title>Home</title><main><button>Timeline ready</button></main>"""
        if self.path == "/v1/recovery":
            page = b"""<!doctype html><title>Project</title>
            <button onclick="this.remove();document.querySelector('section').hidden=false">Show Overview</button>
            <section hidden><button>Overview ready</button>
            <input aria-label="Destination" oninput="if(this.value==='hello')this.previousElementSibling.textContent='Draft ready'">
            </section>"""
        if self.path == "/v1/likes":
            page = b"""<!doctype html><title>Local likes</title>
            <button onclick="this.textContent='Explored'">Explore</button>
            <article><span data-post-text>Example A</span>
            <button role="checkbox" aria-checked="false" onclick="this.setAttribute('aria-checked','true');this.textContent='63 Likes. Unlike'">62 Likes. Like</button></article>
            <article><span data-post-text>Example B</span>
            <button onclick="document.body.innerText='Wrong post'">8 Likes. Like</button></article>"""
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
        assert body["model"] == "test"
        prompt = body["messages"][0]["content"]
        if "User request: Click the project overview tile" in prompt:
            if "Overview ready" in prompt:
                step = dict(kind="finish", target=0, value="Opened the overview.")
            else:
                target = 1 if "last proposed action was rejected" in prompt else 99
                step = dict(kind="click", target=target, value="")
            return self.completion(step)
        planned_like = "Click Explore and like the first post" in prompt
        assert "Play" in prompt or planned_like
        if planned_like:
            assert "2 checkbox 62 Likes. Like" in prompt
        ranking = "Choose one visible video" in prompt
        if ranking:
            assert "Play video Ocean" in prompt and "Play video Hidden" not in prompt
        second = ranking or (planned_like and "1 button Explored" in prompt)
        self.completion(dict(kind="click", target=2 if second else 1, value=""))

    def completion(self, step):
        action = json.dumps(step)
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
