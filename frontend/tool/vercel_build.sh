#!/usr/bin/env bash
# Builds the web app on Vercel (its build machines have no Flutter): fetches the pinned
# Flutter, then builds for production against the server named by API_ORIGIN.
# Vercel settings: root directory `frontend`, build command `bash tool/vercel_build.sh`,
# output directory `build/web`, environment variable API_ORIGIN (https://<server host>),
# production branch `live-app` (it moves only when what the app ships changed).
set -euo pipefail
FLUTTER_VERSION="3.38.10"
: "${API_ORIGIN:?set API_ORIGIN to the server origin, e.g. https://midnight-village-anthelion.vercel.app}"
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
if [ ! -x "$HOME/flutter/bin/flutter" ]; then
  git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$HOME/flutter"
fi
export PATH="$HOME/flutter/bin:$PATH"
export FLUTTER_SUPPRESS_ANALYTICS=true CI=true
flutter config --no-analytics >/dev/null 2>&1 || true
flutter pub get
# Which commit this build is: compiled into the app (BUILD_COMMIT: it asks /commit.txt
# whether it is still the live one and reloads itself when it is not, lib/core/update/)
# and written to /commit.txt (the check after each merge waits until the live app serves
# the merged one: tool/deployed_check.py at the repo root reads it).
BUILD_COMMIT="${VERCEL_GIT_COMMIT_SHA:-}"
defines=(--dart-define=ENV=prod --dart-define="API_ORIGIN=$API_ORIGIN"
  --dart-define="BUILD_COMMIT=$BUILD_COMMIT")
# Both builds in one: WebAssembly drawing on its own thread, which Flutter's loader picks
# where the browser can run it (cross-origin isolated by frontend/vercel.json), and the
# JavaScript build everywhere else and for `?classic` (web/flutter_bootstrap.js).
flutter build web --wasm --release --no-web-resources-cdn "${defines[@]}"
printf '%s\n' "$BUILD_COMMIT" > build/web/commit.txt
# Fail the deploy if the toolbar slipped in.
bash tool/check_release_has_no_debug.sh build/web
# The try-it links /classic/, /next-msaa/ (docs/dev/deploy-vercel.md, "The try-it links"),
# last: each writes its own folder of build/web only, and whatever they do the default
# deploys (a link that fails or has the toolbar is left out, by name).
bash tool/try_it_build.sh "${defines[@]}" || echo "TRY-IT FAILED: the try-it step stopped (exit $?); the app deploys without the links it had not finished." >&2
