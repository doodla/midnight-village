"""The app's side of `just phone-frames` (run.sh): the one check of the headers it
sends, and the file server, which answers as the live host does.

    app_server.py check "<headers>"                 exit 2 with the reason unless valid
    app_server.py serve <packed> <port> "<headers>" [<net> <log>]

`<packed>` is what pack.cjs made of the build: every file with its type, ETag and brotli copy,
and vercel.json's rewrites and cache headers. Every response carries `<headers>` too. A file
the browser holds unchanged is a 304, as on the live address.

`<net>` and `<log>` are for the openings (tool/chrome_bench/openings.py). With a network of
NETS every answer waits its latency and all of them share its one line down. The delay is
here and not in Chrome because Chrome's own slows a page's requests, never its service
worker's. `<log>` gets a line per answer: [started, ended (s), path, status, bytes sent,
asked by the service worker itself (or for its script), sent whole (not dropped)].

Headers are "Name: value; Name: value": a name is an HTTP token, a value is not empty and holds no line break and no `;` (it
separates headers, so a header whose value needs one, CSP or HSTS, cannot be sent).
"""

import http.server
import json
import re
import sys
import threading
import time
from http import HTTPStatus
from urllib.parse import urlsplit

TOKEN = re.compile(r"[!#$%&'*+.^_`|~0-9A-Za-z-]+")
# The bench's networks: ms of latency, bytes a second down and up.
PHONE = {"latency": 150, "down": 9e6 / 8, "up": 3e6 / 8}
NETS = {"phone": PHONE, "none": None}
CHUNK = 16 << 10


def headers(said):
    """[(name, value)] from "Name: value; Name: value"; ValueError says what is wrong."""
    out = []
    for part in said.split(";"):
        if not part.strip():
            continue
        if "\r" in part or "\n" in part:
            raise ValueError(f"{part!r} holds a line break")
        name, colon, value = part.partition(":")
        name, value = name.strip(), value.strip()
        if not colon:
            raise ValueError(f"{part.strip()!r} has no ':'")
        if not TOKEN.fullmatch(name):
            raise ValueError(f"{part.strip()!r} has no header name before its ':'")
        if not value:
            raise ValueError(f"{part.strip()!r} has no value")
        out.append((name, value))
    return out


class Packed:
    """What pack.cjs wrote, and which file answers for an address."""

    def __init__(self, folder):
        with open(f"{folder}/index.json") as f:
            index = json.load(f)
        self.files = index["files"]
        self.rewrites = [re.compile(r["source"]) for r in index["rewrites"]]
        self.pages = [r["destination"] for r in index["rewrites"]]
        self.caches = [(re.compile(c["source"]), c["value"]) for c in index["caches"]]

    def at(self, path):
        """(its file or None, its Cache-Control) for an address: the last rule that fits."""
        cache = [v for source, v in self.caches if source.fullmatch(path)][-1]
        found = self.files.get(path)
        for source, page in zip(self.rewrites, self.pages, strict=True):
            if found is None and source.fullmatch(path):
                found = self.files.get(page)
        return found, cache


class Line:
    """One phone's line down: each answer waits the latency, then takes its turn."""

    def __init__(self, net):
        self.latency = net["latency"] / 1000 if net else 0
        self.rate = net["down"] if net else 0
        self.free, self.turn = 0.0, threading.Lock()

    def answer(self):
        time.sleep(self.latency)

    def carry(self, size):
        if not self.rate:
            return
        with self.turn:
            self.free = max(self.free, time.monotonic()) + size / self.rate
            until = self.free
        time.sleep(max(0.0, until - time.monotonic()))


def server(packed, port, extra, net=None, log=None):
    line, wrote, workers = Line(net), threading.Lock(), set()

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"  # one connection, many files, as a browser asks
        disable_nagle_algorithm = True

        def do_GET(self):
            began = time.time()
            path = self.path.split("?")[0]
            found, cache = packed.at(path)
            said, body = [("Cache-Control", cache)], b""
            if any(name.lower() == "cache-control" for name, _ in extra):
                said = []
            said += extra
            if found is None:
                status, body = HTTPStatus.NOT_FOUND, b"The page could not be found\n"
                said.append(("Content-Type", "text/plain; charset=utf-8"))
            else:
                held = self.headers.get("If-None-Match", "")
                same = found["etag"] in re.findall(r'"([^"]*)"', held)
                br = "br" in self.headers.get("Accept-Encoding", "") and "br" in found
                weak = "W/" if br and not same else ""
                said.append(("ETag", f'{weak}"{found["etag"]}"'))
                status = HTTPStatus.NOT_MODIFIED if same else HTTPStatus.OK
                if not same:
                    said.append(("Content-Type", found["type"]))
                    if br:
                        said.append(("Content-Encoding", "br"))
                    with open(found["br" if br else "plain"], "rb") as f:
                        body = f.read()
            if status != HTTPStatus.NOT_MODIFIED:
                said.append(("Content-Length", str(len(body))))
            line.answer()
            self.sent = 0
            try:
                self.answer(status, said, body)
                whole = True
            except ConnectionError:
                whole, self.close_connection = False, True
            if log:
                told = [began, time.time(), path, int(status), self.sent]
                told += [self.by_worker(), whole]
                with wrote, open(log, "a") as f:
                    f.write(json.dumps(told) + "\n")

        def by_worker(self):
            """Is this the worker's own request? A page's names the page as where it comes
            from, the worker's names the worker's script."""
            if self.headers.get("Service-Worker") == "script":
                workers.add(self.path.split("?")[0])
                return True
            return urlsplit(self.headers.get("Referer", "")).path in workers

        def answer(self, status, said, body):
            self.head = len(f"HTTP/1.1 {status.value} {status.phrase}\r\n\r\n")
            self.send_response(status)
            for name, value in said:
                self.send_header(name, value)
            line.carry(self.head)
            self.end_headers()
            self.sent = self.head
            for at in range(0, len(body), CHUNK):
                part = body[at : at + CHUNK]
                line.carry(len(part))
                self.wfile.write(part)
                self.sent += len(part)

        def send_header(self, keyword, value):
            self.head += len(f"{keyword}: {value}\r\n")
            super().send_header(keyword, value)

        def log_message(self, *args, **kwargs):
            pass

    return http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)


def main(argv):
    try:
        if argv[0] == "check":
            headers(argv[1])
        elif argv[0] == "serve":
            net, log = argv[4:6] if len(argv) > 4 else ("none", None)
            extra = headers(argv[3])
            server(Packed(argv[1]), int(argv[2]), extra, NETS[net], log).serve_forever()
        else:
            raise ValueError(f"no such command {argv[0]!r}")
    except ValueError as e:
        print(f'[phone-frames] PHONE_FRAMES_HEADERS is "Name: value; Name: value": {e}')
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
