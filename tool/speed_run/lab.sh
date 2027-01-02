#!/usr/bin/env bash
# `just speed-lab [--renderer wasm|js] [--ratio 0.5] [--screen 320x568] [--pictures <folder>]`:
# the speed run (/speed) in this machine's Chrome, and the JSON it copies. Builds the
# release app as the live build does (frontend/tool/vercel_build.sh; kept in
# frontend/build/speed_lab/ while what it is built from is unchanged), but with a server
# address that leads nowhere; packs and serves it as the live host answers
# (tool/phone_frames/pack.cjs, app_server.py). Exit 0 printed, 3 the run stopped or asked
# another address for something, 2 not run.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
front="$root/frontend"
web="$front/build/speed_lab/web"
packed="$front/build/speed_lab/packed"
headers="Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"
commit=$(git -C "$root" rev-parse HEAD)
inputs=(lib web web_worker assets pubspec.yaml pubspec.lock vercel.json)
stamp=$commit-$(cd "$front" && { git diff HEAD --binary -- "${inputs[@]}"
  git ls-files --others --exclude-standard -z -- "${inputs[@]}" | xargs -0 -r sha1sum; } | sha1sum)
if [ "$(cat "$web/../stamp" 2>/dev/null)" != "$stamp" ]; then
  rm -rf "$front/build/speed_lab"
  mkdir -p "$front/build/speed_lab"
  log="$front/build/speed_lab/build.log"
  (cd "$front" && flutter build web --wasm --release --no-web-resources-cdn \
    --dart-define=ENV=prod --dart-define=API_ORIGIN=http://speed-lab.invalid \
    --dart-define="BUILD_COMMIT=$commit" --output "$web" > "$log" 2>&1) || { tail -30 "$log"; exit 2; }
  node "$front/web_worker/fill.cjs" "$web"
  node "$root/tool/phone_frames/pack.cjs" "$web" "$front/vercel.json" "$packed"
  echo "$stamp" > "$web/../stamp"
fi
port=$(uv run --quiet --no-project python -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
uv run --quiet --no-project python -I "$root/tool/phone_frames/app_server.py" serve "$packed" "$port" "$headers" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
trap 'exit 130' INT TERM
chrome=""
for c in /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser; do
  [ -x "$c" ] && chrome=$c && break
done
uv run --quiet --no-project --with playwright==1.65.3 python "$root/tool/speed_run/lab.py" \
  --app "http://127.0.0.1:$port" ${chrome:+--chrome "$chrome"} "$@"
