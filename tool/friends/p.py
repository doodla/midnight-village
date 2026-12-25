#!/usr/bin/env python3
"""p <port> <token> <Name> <command> [args]: one player's own phone and voice."""

import json
import sys
import urllib.error
import urllib.request

port, tok, who, cmd, *a = sys.argv[1:]
r = urllib.request.Request(
    f"http://127.0.0.1:{port}/",
    json.dumps({"who": who, "tok": tok, "cmd": cmd, "args": a}).encode(),
)
o = urllib.request.build_opener(urllib.request.ProxyHandler({}))
try:
    print(o.open(r, timeout=150).read().decode(), end="")
except urllib.error.HTTPError as e:
    print(e.read().decode())
