#!/usr/bin/env bash
# Builds today's app as a folder of static files that plays one made-up game, so its movement can be
# measured on a real phone with no server. Start here: phone_truth.dart is the app's start with other
# edges, scripted_server.dart those edges, game.cjs the game, page.html, page.js and start.js the page
# around the app, site.cjs the folder, meter.js the meter, moving.js what counts as moving, card_scene.dart
# the one card after the game. In the lab only: paths.cjs, and slide.cjs with slide_scene.dart.
# The build is the live one's (tool/vercel_build.sh) but for its entry and an address that cannot exist.
# The folder works under any sub-path, in a sandboxed frame, with no service worker and no isolation
# headers. Without those headers the app draws on the page's own thread; players' phones get them, and
# draw in a worker.
# usage, from frontend/: ../tool/heavy.py -- bash tool/phone_truth/build.sh <folder>
set -euo pipefail
cd "$(dirname "$0")/../.."
flutter build web --wasm --release --no-web-resources-cdn --output build/phone_truth \
  --target tool/phone_truth/phone_truth.dart --dart-define=ENV=prod --dart-define=API_ORIGIN=https://truth.invalid
git describe --always --dirty=+changed --exclude='*' > build/phone_truth/built_from
node tool/phone_truth/site.cjs build/phone_truth "$1"
