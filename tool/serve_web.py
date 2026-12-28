"""Serves the two built web apps: patient preview on 5405, back-office on 5406.

    python tool/serve_web.py
"""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Event, Thread

ROOT = Path(__file__).resolve().parent.parent


class App(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".js": "text/javascript", ".mjs": "text/javascript",
                      ".wasm": "application/wasm"}

    def translate_path(self, path):
        found = Path(super().translate_path(path))
        # Addresses such as /triage belong to the app, which reads them itself.
        return str(found if found.exists() or "." in found.name else Path(self.directory) / "index.html")

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    for name, port in (("patient", 5405), ("backoffice", 5406)):
        folder = ROOT / "apps" / name / "build" / "web"
        if not folder.exists():
            raise SystemExit(f"Build it first: cd apps/{name} && flutter build web")
        server = ThreadingHTTPServer(("127.0.0.1", port), partial(App, directory=str(folder)))
        Thread(target=server.serve_forever, daemon=True).start()
        print(f"{name}: http://localhost:{port}", flush=True)
    try:
        Event().wait()
    except KeyboardInterrupt:
        pass
