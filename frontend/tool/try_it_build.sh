#!/usr/bin/env bash
# The try-it links, <app origin>/<name>/: the same commit built another way, for the owner
# to try beside the live app. Not the default: docs/dev/deploy-vercel.md, "The try-it links".
# Run by tool/vercel_build.sh after the default build, with the same --dart-defines.
# It writes build/web/<name>/ for each link and nothing else in build/web
# (.claude/guardrails/tests/test_try_it_build.py).
# A copy registers no service worker: its page's inlined bootstrap is told there is none,
# and the worker's file is left out. web/flutter_bootstrap.js is shared with the default
# build, so the difference is made here, in the built copies only.
# usage: tool/try_it_build.sh --dart-define=... (run from frontend/)
set -euo pipefail
cd "$(dirname "$0")/.."

# One line per link: its name (its path), its own flutter flags, the headers
# frontend/vercel.json gives it ("Name: value; Name: value"). vercel.json must agree
# (tool/web_smoke/routes.test.cjs). Adding or removing a link is one line here and its
# rules there.
links=(
  "next | --wasm | Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"
  "next-msaa | --dart-define=flutter.canvaskit.msaa=true |"
)

workers='var workers = navigator.serviceWorker;'
for link in "${links[@]}"; do
  IFS='|' read -r name flags _ <<<"$link"
  name="${name// /}"
  read -ra own <<<"$flags"
  work="$PWD/build/try_it/$name"
  out="build/web/$name"
  rm -rf "$work" "$out"
  flutter build web --release --no-web-resources-cdn --base-href "/$name/" "${own[@]}" "$@" \
    --output "$work"
  page="$work/index.html"
  if [ "$(grep -cF -- "$workers" "$page")" != 1 ]; then
    echo "FAIL: $page has no single line '$workers' (web/flutter_bootstrap.js changed):" \
      "the try-it copy would register a service worker. Fix: tool/try_it_build.sh" >&2
    exit 1
  fi
  sed -i "s|$workers|var workers = null;|" "$page"
  rm -f "$work/flutter_service_worker.js"
  mv "$work" "$out"
done
rm -rf build/try_it
