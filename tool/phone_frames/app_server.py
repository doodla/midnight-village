"""The app's side of `just phone-frames` (run.sh): the one check of the headers it
sends, and the file server.

    app_server.py check "<headers>"              exit 2 with the reason unless valid
    app_server.py serve <web> <port> "<headers>" a missing path is index.html; every
                                                 response carries the headers

Headers are "Name: value; Name: value": a name is an HTTP token, a value is not empty and holds no line break and no `;` (it
separates headers, so a header whose value needs one, CSP or HSTS, cannot be sent).
"""

import http.server
import os
import re
import sys

TOKEN = re.compile(r"[!#$%&'*+.^_`|~0-9A-Za-z-]+")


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


def serve(web, port, extra):
    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **k):
            super().__init__(*a, directory=web, **k)

        def send_head(self):
            if not os.path.exists(self.translate_path(self.path)):
                self.path = "/index.html"
            return super().send_head()

        def end_headers(self):
            for name, value in extra:
                self.send_header(name, value)
            super().end_headers()

        def log_message(self, *args, **kwargs):
            pass

    http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


def main(argv):
    try:
        if argv[0] == "check":
            headers(argv[1])
        elif argv[0] == "serve":
            serve(argv[1], int(argv[2]), headers(argv[3]))
        else:
            raise ValueError(f"no such command {argv[0]!r}")
    except ValueError as e:
        print(f'[phone-frames] PHONE_FRAMES_HEADERS is "Name: value; Name: value": {e}')
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
