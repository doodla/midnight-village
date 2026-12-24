#!/usr/bin/env -S uv run --quiet --no-project
"""One moment of the night, to be judged: the painted board beside today's.

    tool/board_moment.py [--port 8790] [--js]

Builds test_screens/board_moment_main.dart as the live app is built (WebAssembly with the
JavaScript build beside it, release, no CDN), with BOLD_BOARD on and the recorded Seer's
`/me/` in it, and serves it with the live host's two cross-origin headers until stopped.
It prints the address once it answers; the query words are in that entry's head.
`--js` runs the JavaScript build in every browser, as an iPhone does.
"""

import argparse
import base64
import http.server
import pathlib
import subprocess

FRONTEND = pathlib.Path(__file__).resolve().parent.parent
SAMPLE = FRONTEND.parent / "contract_samples/http/game/me_choose_prompt_seer.json"
HEADERS = {
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "credentialless",
    "Cache-Control": "no-cache",
}
CHOICE = "var settings = {};"
JS_ONLY = "var settings = { config: MV_JS };"


def build():
    me = base64.b64encode(SAMPLE.read_bytes()).decode()
    command = ["tool/web_build_cached.sh", "--wasm", "--release"]
    command += ["-t", "test_screens/board_moment_main.dart", "--no-web-resources-cdn"]
    command += ["--dart-define=BOLD_BOARD=true", f"--dart-define=MOMENT_ME={me}"]
    done = subprocess.run(
        command, cwd=FRONTEND, check=True, stdout=subprocess.PIPE, text=True
    )
    return done.stdout.strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8790)
    parser.add_argument("--js", action="store_true")
    asked = parser.parse_args()
    folder = build()
    page = (pathlib.Path(folder) / "index.html").read_text()
    if asked.js:
        if page.count(CHOICE) != 1:
            raise SystemExit("web/flutter_bootstrap.js no longer picks its build here")
        page = page.replace(CHOICE, JS_ONLY)

    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *args):
            super().__init__(*args, directory=folder)

        def end_headers(self):
            for name, value in HEADERS.items():
                self.send_header(name, value)
            super().end_headers()

        def do_GET(self):
            if self.path.split("?")[0] not in ("/", "/index.html"):
                return super().do_GET()
            body = page.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_request(self, code="-", size="-"):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", asked.port), Handler)
    print(
        f"http://localhost:{server.server_port}/?scene=board&players=10&auto=0",
        flush=True,
    )
    server.serve_forever()


if __name__ == "__main__":
    main()
