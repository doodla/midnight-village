"""The village-front experiment's files and its slowed line (up.sh starts it).

    serve.py <packed build> <front.html> [--net none|table]

On 18860, the app as built, answered as the live host answers it. The page of a table's link
gets the plain front (`village_front.html`) laid into it, read again on every request, so the
front is tried with no new build; `?today` in the address leaves it out: the app as it is. On
18861, the server (18862) as a phone reaches it.

`--net table` is a normal mobile line: 60 ms there and back, 10 Mbit/s down for the app's
files, and two trips more for each new connection (TCP and TLS, which a local address does not
have and a real one does).
"""

import gzip
import http.server
import socket
import sys
import threading
import time
from http import HTTPStatus
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "phone_frames"))
import app_server

APP, API_LINE, API = 18860, 18861, 18862
TRIP = 0.060
NETS = {"none": None, "table": {"latency": TRIP * 1000, "down": 10e6 / 8}}
ISOLATED = [
    ("Cross-Origin-Opener-Policy", "same-origin"),
    ("Cross-Origin-Embedder-Policy", "credentialless"),
]


def app(packed_dir, front, net):
    packed, line = app_server.Packed(packed_dir), app_server.Line(net)

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        disable_nagle_algorithm = True

        def setup(self):
            super().setup()
            if net:
                time.sleep(2 * TRIP)

        def do_GET(self):
            path, _, query = self.path.partition("?")
            found, cache = packed.at(path)
            if found is None:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            page = path.startswith("/join/") and "today" not in query
            held = f'"{found["etag"]}"' in self.headers.get("If-None-Match", "")
            line.answer()
            headers = [("Cache-Control", cache), *ISOLATED]
            if page:
                whole = Path(found["plain"]).read_text()
                laid = front.read_text().replace(
                    "%API%", f"http://127.0.0.1:{API_LINE}"
                )
                body = gzip.compress(
                    whole.replace("<body>", "<body>\n" + laid, 1).encode()
                )
                headers.append(("Content-Encoding", "gzip"))
            elif held:
                self.answer(HTTPStatus.NOT_MODIFIED, headers, b"")
                return
            else:
                br = "br" in found and "br" in self.headers.get("Accept-Encoding", "")
                body = Path(found["br" if br else "plain"]).read_bytes()
                if br:
                    headers.append(("Content-Encoding", "br"))
                headers.append(("ETag", f'"{found["etag"]}"'))
            headers.append(("Content-Type", found["type"]))
            headers.append(("Content-Length", str(len(body))))
            self.answer(HTTPStatus.OK, headers, body)

        def answer(self, status, headers, body):
            try:
                self.send_response(status)
                for name, value in headers:
                    self.send_header(name, value)
                self.end_headers()
                for at in range(0, len(body), app_server.CHUNK):
                    part = body[at : at + app_server.CHUNK]
                    line.carry(len(part))
                    self.wfile.write(part)
            except ConnectionError:
                self.close_connection = True

        def log_message(self, *args, **kwargs):
            pass

    return http.server.ThreadingHTTPServer(("127.0.0.1", APP), Handler)


def carry(source, to, delay):
    """Bytes from one socket to the other, each `delay` late, in order."""
    due, more = [], threading.Condition()

    def give():
        while True:
            with more:
                while not due:
                    more.wait()
                at, data = due.pop(0)
            time.sleep(max(0.0, at - time.monotonic()))
            try:
                if data:
                    to.sendall(data)
                else:
                    to.shutdown(socket.SHUT_WR)
            except OSError:
                return
            if not data:
                return

    threading.Thread(target=give, daemon=True).start()
    while True:
        try:
            data = source.recv(65536)
        except OSError:
            data = b""
        with more:
            due.append((time.monotonic() + delay, data))
            more.notify()
        if not data:
            return


def api_line(net):
    def one(phone):
        if net:
            time.sleep(2 * TRIP)
        try:
            server = socket.create_connection(("127.0.0.1", API))
        except OSError:
            phone.close()
            return
        for end in (phone, server):
            end.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        half = TRIP / 2 if net else 0
        threading.Thread(target=carry, args=(phone, server, half), daemon=True).start()
        carry(server, phone, half)

    listening = socket.create_server(("127.0.0.1", API_LINE), backlog=64)
    while True:
        phone, _ = listening.accept()
        threading.Thread(target=one, args=(phone,), daemon=True).start()


if __name__ == "__main__":
    packed_dir, front_file, *rest = sys.argv[1:]
    speed = NETS[rest[1]] if rest[:1] == ["--net"] else None
    threading.Thread(target=api_line, args=(speed,), daemon=True).start()
    print(
        f"[village-front] http://127.0.0.1:{APP}  line: {rest[1:] or 'none'}",
        flush=True,
    )
    app(packed_dir, Path(front_file), speed).serve_forever()
