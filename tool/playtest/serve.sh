#!/usr/bin/env bash
# A playtest table's server and both web builds, kept up until killed: its own harness
# backend and database, the app built as Vercel builds it (WebAssembly and JavaScript),
# served twice: with Vercel's isolation headers, and without them, where the WebAssembly
# build draws on the page's own thread (play.py --app http://127.0.0.1:8013). For the
# JavaScript build play.py --js hides main.dart.mjs: the loader falls back to it.
# usage: tool/playtest/serve.sh   (ports: PLAYTEST_API 8011, PLAYTEST_WASM 8012, PLAYTEST_PLAIN 8013)
# PLAYTEST_H2=8014: the app talks to the server through h2_front.mjs, over HTTP/2 as live;
# the port after it is the same door over HTTP/1.1 (play.py --http1).
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
api=${PLAYTEST_API:-8011} wasm=${PLAYTEST_WASM:-8012} plain=${PLAYTEST_PLAIN:-8013}
h2=${PLAYTEST_H2:-}
origin="http://127.0.0.1:$api"
if [ -n "$h2" ]; then origin="https://127.0.0.1:$h2"; fi
out="$root/frontend/build/playtest_web"
stamp="$(git -C "$root" rev-parse HEAD:frontend)-$origin"
if [ "$(cat "$out/.stamp" 2>/dev/null)" != "$stamp" ]; then
  (cd "$root/frontend" && "$root/tool/heavy.py" --name playtest-build -- flutter build web --wasm --release \
    --no-web-resources-cdn --dart-define=ENV=prod --dart-define=API_ORIGIN="$origin" \
    --dart-define=BUILD_COMMIT= --output "$out")
  echo "$stamp" > "$out/.stamp"
fi
# As frontend/tool/vercel_build.sh and then the live host: the app's own service worker, and
# every file packed for app_server.py. A checkout from before either goes without.
app="$out"
if [ -f "$root/tool/phone_frames/pack.cjs" ]; then
  app="$root/frontend/build/playtest_packed"
  [ ! -d "$root/frontend/web_worker" ] || node "$root/frontend/web_worker/fill.cjs" "$out"
  rm -f "$out/.stamp"
  node "$root/tool/phone_frames/pack.cjs" "$out" "$root/frontend/vercel.json" "$app"
  echo "$stamp" > "$out/.stamp"
fi
backend="" servers=()
# Stops what this run started: the backend's whole process group, hard after a grace.
cleanup() {
  if [ -n "$backend" ] && kill -0 -- "-$backend" 2>/dev/null; then
    kill -TERM -- "-$backend" 2>/dev/null || true
    for _ in $(seq 1 50); do
      kill -0 -- "-$backend" 2>/dev/null || break
      sleep 0.1
    done
    kill -KILL -- "-$backend" 2>/dev/null || true
  fi
  if [ ${#servers[@]} -gt 0 ]; then kill "${servers[@]}" 2>/dev/null || true; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM
set -m
(cd "$root" && HARNESS_PORT=$api HARNESS_DB_NAME=midnight_village_harness_playtest exec just harness-serve) &
backend=$!
set +m
iso="Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"
app_server="$root/tool/phone_frames/app_server.py"
serve() {
  uv run --quiet --no-project python -I "$app_server" serve "$app" "$1" "$2" &
  servers+=($!)
}
serve "$wasm" "$iso"
serve "$plain" "X-Playtest: without isolation"
if [ -n "$h2" ]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj /CN=127.0.0.1 \
    -keyout "$out/../playtest_h2.key" -out "$out/../playtest_h2.crt" 2>/dev/null
  node "$root/tool/playtest/h2_front.mjs" "$h2" "$api" "$out/../playtest_h2.key" "$out/../playtest_h2.crt" &
  servers+=($!)
  node "$root/tool/playtest/h2_front.mjs" "$((h2 + 1))" "$api" "$out/../playtest_h2.key" "$out/../playtest_h2.crt" http1 &
  servers+=($!)
fi
wait
