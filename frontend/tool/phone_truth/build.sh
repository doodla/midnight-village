#!/usr/bin/env bash
# Builds the app as a folder of static files that plays one made-up game, so its movement can be
# measured on a real phone with no server: today's app, or the new one behind its switch. One page
# holds both and plays one at a time. Start here: phone_truth.dart is the app's start with other
# edges, scripted_server.dart those edges, game.cjs the game, page.html, page.js and start.js the page
# around the app, site.cjs the folder, meter.js the meter, moving.js what counts as moving, saver.js what
# saves each run in the database of the page that holds it (with none, it plays all the same), paths.cjs
# (in the lab only) what the drawing takes.
# The build is the live one's (tool/vercel_build.sh) but for its entry and an address that cannot exist.
# The folder works under any sub-path, in a sandboxed frame, with no service worker and no isolation
# headers. Without those headers the app draws on the page's own thread; players' phones get them, and
# draw in a worker.
# usage, from frontend/: ../tool/heavy.py -- bash tool/phone_truth/build.sh today
#                        ../tool/heavy.py -- bash tool/phone_truth/build.sh new
#                        node tool/phone_truth/site.cjs build/phone_truth_today build/phone_truth_new <folder>
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${1:-}" in
  today) ahead=false ;;
  new) ahead=true ;;
  *) echo "which one: today or new?" >&2; exit 2 ;;
esac
built="build/phone_truth_$1"
flutter build web --wasm --release --no-web-resources-cdn --output "$built" \
  --target tool/phone_truth/phone_truth.dart --dart-define=ENV=prod --dart-define=API_ORIGIN=https://truth.invalid \
  --dart-define=NEXT_SCREEN_AHEAD=$ahead
git describe --always --dirty=+changed --exclude='*' > "$built/built_from"
