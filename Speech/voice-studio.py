"""Run Caramel's editor over loopback, with generated files outside the app."""

from concurrent.futures import ThreadPoolExecutor
from http.server import ThreadingHTTPServer
from pathlib import Path
import sys


def main():
    root = Path(sys.argv[1]).resolve()
    sys.path.insert(0, str(root))
    import caramel
    import web

    output = Path(sys.argv[2])
    caramel.OUT_DIR = output
    web.OUT_DIR = output

    class LocalHandler(web.Handler):
        def parse_request(self):
            if not super().parse_request():
                return False
            if self.headers.get("Host") != f"127.0.0.1:{self.server.server_port}":
                self.send_error(403)
                return False
            return True

    with ThreadPoolExecutor(max_workers=1) as pool, ThreadingHTTPServer(("127.0.0.1", 0), LocalHandler) as server:
        server.model = pool
        server.engine = pool.submit(caramel.CaramelEngine, root / "weights").result()
        print(server.server_port, flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
