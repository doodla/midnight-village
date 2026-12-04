#!/usr/bin/env bash
# The try-it links, <app origin>/<name>/: the same commit built another way, for the owner
# to try beside the live app. Not the default: docs/dev/deploy-vercel.md, "The try-it links".
# Run by tool/vercel_build.sh after the default build, with the same --dart-defines.
# It writes build/web/<name>/ for each link and nothing else in build/web
# (.claude/guardrails/tests/test_try_it_build.py), with <name>/commit.txt a copy of the
# default's (tool/deployed_try_it.py checks it), so it runs after commit.txt is written.
# A copy registers no service worker: its page's inlined bootstrap is told there is none,
# and the worker's file is left out. web/flutter_bootstrap.js is shared with the default
# build, so the difference is made here, in the built copies only.
# usage: tool/try_it_build.sh --dart-define=... (run from frontend/)
set -euo pipefail
cd "$(dirname "$0")/.."

# One line per link: its name (its path), its flutter flags after `build web --release
# --base-href /<name>/` (nothing else is added but the defines), the headers
# frontend/vercel.json gives it ("Name: value; Name: value"). vercel.json must agree
# (tool/web_smoke/routes.test.cjs). Adding or removing a link is one line here and its
# rules there. /classic/ is the app as it was built before the default became
# WebAssembly: that command exactly, with its own base href
# (.claude/guardrails/tests/test_try_it_build.py).
links=(
  "classic | |"
)

# A link that fails is left out, never half there: each is built and checked in
# build/try_it/<name>/ and moved into build/web/ whole, and the deploy goes on without it
# ("TRY-IT FAILED: <name>" in the build log; the check after the deploy names it too).
left_out() {
  echo "TRY-IT FAILED: $1: $2. The app deploys without /$1/." >&2
  rm -rf "build/try_it/$1" "build/web/$1"
}

workers='var workers = navigator.serviceWorker;'
for link in "${links[@]}"; do
  IFS='|' read -r name flags _ <<<"$link"
  name="${name// /}"
  read -ra own <<<"$flags"
  work="$PWD/build/try_it/$name"
  rm -rf "$work" "build/web/$name"
  if ! flutter build web --release --base-href "/$name/" "${own[@]}" "$@" --output "$work"; then
    left_out "$name" "flutter build web failed"
    continue
  fi
  page="$work/index.html"
  if [ ! -f "$page" ] || [ "$(grep -cF -- "$workers" "$page")" != 1 ]; then
    left_out "$name" "its page has no single line '$workers' (web/flutter_bootstrap.js changed),
so it would register a service worker. Fix: tool/try_it_build.sh"
    continue
  fi
  if ! bash tool/check_release_has_no_debug.sh "$work"; then
    left_out "$name" "the /debug toolbar is in it"
    continue
  fi
  if ! { sed -i "s|$workers|var workers = null;|" "$page" &&
    rm -f "$work/flutter_service_worker.js" &&
    cp build/web/commit.txt "$work/commit.txt" &&
    mv "$work" "build/web/$name"; }; then
    left_out "$name" "its copy could not be finished"
  fi
done
rm -rf build/try_it
