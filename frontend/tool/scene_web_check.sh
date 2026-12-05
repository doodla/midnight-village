#!/usr/bin/env bash
# Browser check of the nightfall and the dawn: builds the standalone demo that hosts both on the real
# primitives and art (test_screens/scene_demo_main.dart), serves it on a free port, and drives it in
# headless Chrome at 1x and 4x CPU throttle (Playwright), printing the requestAnimationFrame deltas
# of each scene next to today's crossfade. Headless Chrome here has no GPU (software rendering), so
# the numbers are for comparing the scenes with the crossfade, not a phone's frame rate.
# Needs Chrome (CHROME, default /usr/bin/google-chrome) and `npm`. Usage: tool/scene_web_check.sh [outdir]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"
export CHROME="${CHROME:-/usr/bin/google-chrome}"
# Two builds: the card's hold ring still (a later game) and breathing (a first game).
# Each is built again only when what goes into it changed (tool/web_build_cached.sh).
WEB="$(tool/web_build_cached.sh --release -t test_screens/scene_demo_main.dart --no-web-resources-cdn 2>/dev/null)"
WEB_RING="$(tool/web_build_cached.sh --release -t test_screens/scene_demo_main.dart --no-web-resources-cdn \
  --dart-define=RING=true 2>/dev/null)"
free_port() { uv run --quiet --no-project python -c 'import socket; s=socket.socket(); s.bind(("",0)); print(s.getsockname()[1])'; }
PORT="$(free_port)"
PORT_RING="$(free_port)"
# The servers are the background jobs themselves (not a subshell around them), so the trap
# below stops the server and not only the shell that started it.
uv run --quiet --no-project python -m http.server --directory "$WEB" "$PORT" >/dev/null 2>&1 &
SERVER=$!
uv run --quiet --no-project python -m http.server --directory "$WEB_RING" "$PORT_RING" >/dev/null 2>&1 &
SERVER_RING=$!
trap 'kill $SERVER $SERVER_RING 2>/dev/null || true' EXIT
mkdir -p "$OUT/pw"
cp tool/scene_web_measure.js "$OUT/pw/measure.js"
(cd "$OUT/pw" && npm init -y >/dev/null 2>&1 && npm i playwright-core >/dev/null 2>&1)
sleep 1
echo "== hold ring still =="
(cd "$OUT/pw" && node measure.js "http://localhost:$PORT/" "$OUT/web-shot")
echo "== hold ring breathing (a first game) =="
(cd "$OUT/pw" && node measure.js "http://localhost:$PORT_RING/" "$OUT/web-ring-shot")
