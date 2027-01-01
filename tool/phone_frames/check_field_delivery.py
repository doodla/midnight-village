# /// script
# requires-python = ">=3.14"
# dependencies = ["playwright==1.65.3"]
# ///
"""Check delivery from a release build in Chrome with two loopback origins.

Build as in frontend/tool/vercel_build.sh with a BUILD_COMMIT and
API_ORIGIN=http://127.0.0.1:8237. Run from the repo root:

    uv run tool/phone_frames/check_field_delivery.py frontend/build/web --chrome /usr/bin/chromium

No account or game needed. One failed online count on the opening screen
gives the real recorder something to report even before a player taps.
"""

import argparse
import json
import re
from contextlib import contextmanager
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright

API = "http://127.0.0.1:8237"
REPORT = "/api/observe/summary/"
MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/140.0.0.0 Safari/537.36"
SAVED = "() => Object.keys(localStorage).filter(k => k.startsWith('mv.field.')).map(k => localStorage[k])"


@contextmanager
def serve(root, reject_first):
    reports = []
    counts = []

    class Handler(SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=root, **kwargs)

        def log_message(self, *args, **kwargs):
            pass

        def end_headers(self):
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
            self.send_header("Cross-Origin-Embedder-Policy", "credentialless")
            self.send_header("Access-Control-Allow-Origin", origin)
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "*")
            super().end_headers()

        def reply(self, status=204, body=b""):
            self.send_response(status)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(body)

        def do_OPTIONS(self):
            self.reply()

        def do_GET(self):
            if self.server is api:
                if self.path != "/api/stats/online/":
                    return self.reply(404)
                counts.append(self.path)
                return self.reply(
                    503 if len(counts) == 1 else 200, b'{"players":0,"tables":0}'
                )
            if self.path.startswith("/_vercel/"):
                return self.reply()
            if self.path == "/empty":
                return self.reply(200, b"{}")
            super().do_GET()

        def do_POST(self):
            size = int(self.headers.get("Content-Length", 0))
            if (
                self.server is not api
                or self.path != REPORT
                or self.headers.get("Origin") != origin
                or any(
                    header in self.headers
                    for header in ("Cookie", "Authorization", "Referer")
                )
                or not 0 < size <= 8192
            ):
                return self.reply(400)
            reports.append(self.rfile.read(size))
            self.reply(503 if reject_first and len(reports) == 1 else 204)

    with (
        ThreadingHTTPServer(("127.0.0.1", 8237), Handler) as api,
        ThreadingHTTPServer(("127.0.0.1", 0), Handler) as web,
    ):
        origin = f"http://127.0.0.1:{web.server_port}"
        for server in (web, api):
            Thread(target=server.serve_forever, daemon=True).start()
        try:
            yield origin, reports
        finally:
            web.shutdown()
            api.shutdown()


def check(browser, root, case):
    offline = case == "offline close"
    refused = case == "storage refused"
    with (
        serve(root, not offline) as (origin, reports),
        browser.new_context(user_agent=MAC) as context,
    ):
        page = context.new_page()
        if refused:
            page.add_init_script("""Object.defineProperty(window,'localStorage',
              {get() { throw new DOMException('Blocked', 'SecurityError'); }});""")
        # Wait for the count to recover so the failure has already been recorded.
        with page.expect_response(
            lambda r: (
                r.url == API + "/api/stats/online/"
                and r.request.method == "GET"
                and r.status == 200
            )
        ):
            page.goto(origin)
        if offline:
            blank = context.new_page()
            blank.goto(origin + "/empty")
            context.set_offline(True)
            with page.expect_event("close"):
                page.close(run_before_unload=True)
            saved = blank.evaluate(SAVED)
            assert not reports and len(saved) == 1, (
                "Missing offline report on tab close"
            )
            context.set_offline(False)
            with blank.expect_response(
                lambda r: r.url == API + REPORT and r.status == 204
            ):
                blank.goto(origin)
            assert reports == [saved[0].encode()], "Wrong or duplicate replay"
            page = blank
        else:
            with page.expect_response(
                lambda r: r.url == API + REPORT and r.status == 503
            ):
                page.evaluate("window.dispatchEvent(new Event('pagehide'))")
            with page.expect_response(
                lambda r: r.url == API + REPORT and r.status == 204
            ):
                if not refused:
                    assert [reports[0].decode()] == page.evaluate(SAVED), "Lost on 503"
            assert len(reports) == 2 and reports[0] == reports[1], (
                "Retry changed the report"
            )
        if not refused:
            page.wait_for_function(f"() => ({SAVED})().length === 0")
        body = json.loads(reports[0])
        assert re.fullmatch(r"[0-9a-f]{32}", body["delivery_id"])
        assert body["env"]["agent"] == "mac os chrome"
        # A real close can precede the browser's queued offline event.
        assert body["end"] in (("disconnect", "hidden") if offline else ("hidden",))
        assert body["failed"]["GET /api/stats/online/"]["server_error"] == 1
        print(f"PASS {case}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--chrome", required=True)
    args = parser.parse_args()
    for name in ("main.dart.js", "main.dart.wasm"):
        if name.endswith(".wasm") and not (args.root / name).exists():
            continue
        data = (args.root / name).read_bytes()
        if API.encode() not in data or b"observe/summary" not in data:
            parser.error(f"{name} must be a reporting build for {API}")
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=args.chrome,
            args=[
                "--no-proxy-server",
                "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
                "--enable-unsafe-swiftshader",
            ],
        )
        for case in ("offline close", "503 retry", "storage refused"):
            check(browser, args.root, case)
        browser.close()


if __name__ == "__main__":
    main()
