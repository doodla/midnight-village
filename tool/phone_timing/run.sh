#!/usr/bin/env bash
# `just phone-timing [rounds] [args for phone_timing.py]`: tap to guest screen on a
# slowed phone (CPU 4x slower, 150 ms latency), the deal and play again, against
# a budget (phone_timing.py). Starts its own backend on a free port (`just
# harness-serve`), builds the release web app for it, serves it, runs a headless
# Chrome guest, and stops what it started. About five minutes, most of it the
# build. Not in the required checks: it needs Chrome and a web build.
# PHONE_TIMING_FRONTEND=<a frontend folder> times another build (main, to compare).
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
rounds=${1:-3}
shift || true
free() { uv run --quiet --no-project python -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
# A fixed backend port by default, so the web build (which names it) is the
# cached one on the next run (frontend/tool/web_build_cached.sh).
api_port=${PHONE_TIMING_PORT:-18791}
app_port=$(free)
work=$(mktemp -d)
backend=""
server=""
# Stops what this run started (done, failed, Ctrl-C or killed): the backend's whole
# process group (just, uv, runserver: a `kill` of one pid left runserver up), with a hard
# kill after a short grace, and the app's file server. Nothing else.
cleanup() {
  if [ -n "$backend" ] && kill -0 -- "-$backend" 2>/dev/null; then
    kill -TERM -- "-$backend" 2>/dev/null || true
    for _ in $(seq 1 50); do
      kill -0 -- "-$backend" 2>/dev/null || break
      sleep 0.1
    done
    kill -KILL -- "-$backend" 2>/dev/null || true
  fi
  if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

echo "[phone-timing] backend on $api_port"
# Job control on: the backend gets a process group of its own (its pid).
set -m
(cd "$root" && HARNESS_PORT=$api_port exec just harness-serve > "$work/backend.log" 2>&1) &
backend=$!
set +m

echo "[phone-timing] building the web app (release) for it"
fe=${PHONE_TIMING_FRONTEND:-$root/frontend}
defines=(--release --dart-define=ENV=prod --dart-define=API_ORIGIN="http://127.0.0.1:$api_port")
if [ -x "$fe/tool/web_build_cached.sh" ]; then
  web=$("$fe/tool/web_build_cached.sh" "${defines[@]}" 2> "$work/build.log") ||
    { tail -30 "$work/build.log"; exit 2; }
else
  # An older tree (main before the cached builder): its own build.
  web="$work/web"
  (cd "$fe" && flutter build web "${defines[@]}" --output "$web" > "$work/build.log" 2>&1) ||
    { tail -30 "$work/build.log"; exit 2; }
fi

uv run --quiet --no-project python -I -c '
import http.server, os, sys
root, port = sys.argv[1], int(sys.argv[2])
class H(http.server.SimpleHTTPRequestHandler):
    def __init__(s, *a, **k): super().__init__(*a, directory=root, **k)
    def send_head(s):
        if not os.path.exists(s.translate_path(s.path)): s.path = "/index.html"
        return super().send_head()
    def log_message(s, *a): pass
http.server.ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
' "$web" "$app_port" &
server=$!

for _ in $(seq 1 120); do
  curl -sf "http://127.0.0.1:$api_port/api/health/" > /dev/null && break
  sleep 1
done

chrome=""
for c in /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser; do
  [ -x "$c" ] && chrome=$c && break
done
cd "$root"
uv run --quiet --no-project --with playwright==1.65.3 --with httpx==0.29.0 python tool/phone_timing/phone_timing.py \
  --api "http://127.0.0.1:$api_port" --app "http://127.0.0.1:$app_port" \
  --rounds "$rounds" ${chrome:+--chrome "$chrome"} "$@"
