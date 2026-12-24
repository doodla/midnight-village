#!/usr/bin/env bash
# A playtest table's server and both web builds, kept up until killed: its own harness
# backend and database, the app built as Vercel builds it (WebAssembly and JavaScript),
# served twice: with Vercel's isolation headers (Chrome runs the WebAssembly build) and,
# for the JavaScript build, with main.dart.mjs hidden (the loader falls back to it).
# usage: tool/playtest/serve.sh   (ports: PLAYTEST_API 8011, PLAYTEST_WASM 8012, PLAYTEST_JS 8013)
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
api=${PLAYTEST_API:-8011} wasm=${PLAYTEST_WASM:-8012} js=${PLAYTEST_JS:-8013}
out="$root/frontend/build/playtest_web"
stamp="$(git -C "$root" rev-parse HEAD:frontend)-$api"
if [ "$(cat "$out/.stamp" 2>/dev/null)" != "$stamp" ]; then
  (cd "$root/frontend" && "$root/tool/heavy.py" --name playtest-build -- flutter build web --wasm --release \
    --no-web-resources-cdn --dart-define=ENV=prod --dart-define=API_ORIGIN="http://127.0.0.1:$api" \
    --dart-define=BUILD_COMMIT= --output "$out")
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
for port in "$wasm" "$js"; do
  uv run --quiet --no-project python -I "$app_server" serve "$out" "$port" "$iso" &
  servers+=($!)
done
wait
