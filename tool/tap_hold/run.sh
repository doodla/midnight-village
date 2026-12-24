#!/usr/bin/env bash
# `just tap-hold [part,...] [check.py args]`: quick touches tap and held ones hold on the
# real game (check.py). Starts its own backend (`just harness-serve`), builds the
# release web app (cached: frontend/tool/web_build_cached.sh), serves it, plays with a
# headless Chrome phone and three bots, and stops what it started.
# The build is the one players in Chrome get; PHONE_FRAMES_BUILD=js: the JavaScript one,
# what an iPhone and Firefox get. Its flags and headers, and more settings:
# tool/phone_frames/build_kind.sh.
# The backend's port: port.sh.
# TAP_HOLD_BREAK=1: the recorded break. The build under test takes a hold in its timer
# itself, as Flutter's own recognizer does (finger_hold.dart, `_inTheTimer`), and the
# check must fail.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
app_server=$root/tool/phone_frames/app_server.py
. "$root/tool/phone_frames/build_kind.sh"
uv run --quiet --no-project python -I "$app_server" check "$headers" || exit 2
. "$root/tool/tap_hold/port.sh"
app_port=$(free)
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

parts=()
if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then parts=(--parts "$1"); shift; fi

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
echo "[tap-hold] the release web app, the $build build (built once per change: web_build_cached.sh)"
web=$(cd "$root/frontend" && tool/web_build_cached.sh "${flags[@]}" --release "${defines[@]}" 2> "$work/build.log") ||
  { tail -30 "$work/build.log"; exit 2; }

# As the live host answers (tool/phone_frames/pack.cjs).
node "$root/tool/phone_frames/pack.cjs" "$web" "$root/frontend/vercel.json" "$work/packed" || exit 2
uv run --quiet --no-project python -I "$app_server" serve "$work/packed" "$app_port" "$headers" 8>&- &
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
uv run --quiet --no-project --with playwright==1.65.3 --with httpx==0.29.0 --with pillow==12.3.0 python tool/tap_hold/check.py \
  --build "$build" --thread "$thread" \
  --api "http://127.0.0.1:$api_port" --app "http://127.0.0.1:$app_port" \
  ${chrome:+--chrome "$chrome"} ${parts[@]+"${parts[@]}"} "$@"
