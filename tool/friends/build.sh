#!/bin/bash
# build.sh <checkout> <name> <app port> <server port>: a release build that talks to a local server only.
set -euo pipefail
S=${FRIENDS_DIR:?a folder of your own, outside the repo}; root=$1; out=$S/$2
rm -rf "$out/web" "$out/packed"; mkdir -p "$out"; cd "$root/frontend"
flutter build web --wasm --no-web-resources-cdn --release --dart-define=ENV=prod \
  --dart-define=API_ORIGIN=http://127.0.0.1:"$4" --dart-define=BUILD_COMMIT= \
  --dart-define=PUBLIC_ORIGIN=http://127.0.0.1:"$3" --output "$out/web"
node web_worker/fill.cjs "$out/web"
node "$root/tool/phone_frames/pack.cjs" "$out/web" vercel.json "$out/packed"
echo BUILT
