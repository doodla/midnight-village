#!/usr/bin/env bash
# `just tap-hold [part,...] [check.py args]`: quick touches tap and held ones hold on the
# real game (check.py). Starts its own backend (`just harness-serve`), builds the
# release web app (cached: frontend/tool/web_build_cached.sh), serves it, plays with a
# headless Chrome phone and three bots, and stops what it started. A part behind a
# build's switch (parts.py) is played in a second game, on a build with it on.
# The backend's port: port.sh.
# TAP_HOLD_BREAK=1: the recorded break. The build under test takes a hold in its timer
# itself, as Flutter's own recognizer does (finger_hold.dart, `_inTheTimer`), and the
# check must fail.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tool/tap_hold/port.sh"
work=$(mktemp -d)
backend=""
server=""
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

words=""
if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then words=$1; shift; fi
named=$(uv run --quiet --no-project python "$root/tool/tap_hold/parts.py" "$words")
mapfile -t switches <<< "$named"

echo "[tap-hold] backend on $api_port"
set -m
(cd "$root" && HARNESS_PORT=$api_port exec just harness-serve > "$work/backend.log" 2>&1 8>&-) &
backend=$!
set +m

defines=(--dart-define=ENV=prod "--dart-define=API_ORIGIN=http://127.0.0.1:$api_port" --dart-define=BUILD_COMMIT=)
if [ "${TAP_HOLD_BREAK:-}" = 1 ]; then
  echo "[tap-hold] TAP_HOLD_BREAK=1: the recorded break, a hold taken in its timer itself"
  defines+=(--dart-define=tap_hold_break=true)
fi

for _ in $(seq 1 120); do
  curl -sf "http://127.0.0.1:$api_port/api/health/" > /dev/null && break
  sleep 1
done

chrome=""
for c in /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser; do
  [ -x "$c" ] && chrome=$c && break
done
cd "$root"

# One build and one game: the parts behind switch $1 ("": the app as it is).
play() {
  local switch=$1 web app_port code=0
  shift
  echo "[tap-hold] the release web app${switch:+ with $switch} (built once per change: web_build_cached.sh)"
  web=$(cd "$root/frontend" && tool/web_build_cached.sh --release "${defines[@]}" ${switch:+"--dart-define=$switch"} 2> "$work/build.log") ||
    { tail -30 "$work/build.log"; exit 2; }
  app_port=$(free)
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
' "$web" "$app_port" 8>&- &
  server=$!
  uv run --quiet --no-project --with playwright==1.65.3 --with httpx==0.29.0 --with pillow==12.3.0 python tool/tap_hold/check.py \
    --api "http://127.0.0.1:$api_port" --app "http://127.0.0.1:$app_port" \
    ${chrome:+--chrome "$chrome"} --parts "$words" --switch "$switch" "$@" || code=$?
  kill "$server" 2>/dev/null || true
  server=""
  return "$code"
}

result=0
for switch in "${switches[@]}"; do
  play "$switch" "$@" || result=$?
done
exit "$result"
