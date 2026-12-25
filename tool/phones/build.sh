#!/usr/bin/env bash
# build.sh <checkout> <out> <api port> <app port>: the release web app players get, built from
# <checkout> for `just phones` (phones.py) and packed as the live host answers for it.
# <out>/headers is written last: a folder without it holds no whole build.
set -euo pipefail
frames=$(cd "$(dirname "$0")/../phone_frames" && pwd)
. "$frames/build_kind.sh"
exec > "$2/build.log" 2>&1
cd "$1/frontend"
flutter pub get
flutter build web "${flags[@]}" --release --dart-define=ENV=prod \
  --dart-define=API_ORIGIN="http://127.0.0.1:$3" --dart-define=BUILD_COMMIT= \
  --dart-define=PUBLIC_ORIGIN="http://127.0.0.1:$4" --output "$2/web"
[ ! -d web_worker ] || node web_worker/fill.cjs "$2/web"
node "$frames/pack.cjs" "$2/web" vercel.json "$2/packed"
printf '%s' "$headers" > "$2/headers"
