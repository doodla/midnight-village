#!/usr/bin/env bash
# The one web build of the village-front experiment (README.md beside this file), into
# frontend/build/village_front/. Run it as `just heavy bash tool/village_front/build.sh`.
# The ports are fixed because the build names its server and its table links.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tool/village_front/ports.sh"
out="$root/frontend/build/village_front"
rm -rf "$out"
cd "$root/frontend"
flutter build web --wasm --no-web-resources-cdn --release --dart-define=ENV=prod \
  --dart-define=API_ORIGIN="http://127.0.0.1:$api_line_port" --dart-define=BUILD_COMMIT= \
  --dart-define=PUBLIC_ORIGIN="http://127.0.0.1:$app_port" --output "$out/web"
node web_worker/fill.cjs "$out/web"
node "$root/tool/phone_frames/pack.cjs" "$out/web" vercel.json "$out/packed"
