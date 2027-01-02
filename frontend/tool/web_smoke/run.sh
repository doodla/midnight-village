#!/usr/bin/env bash
# `just web-smoke` (the "Web page smoke" job on GitHub): first routes.test.cjs (frontend/vercel.json
# compiled by Vercel's own `@vercel/routing-utils`) and bootstrap.test.cjs (web/flutter_bootstrap.js:
# a WebAssembly build that fails to start starts the JavaScript one) and web_worker/fill.test.cjs
# (our service worker, filled into each build), and hung_socket.test.cjs (the app's own socket, closed
# while it opens, lets the next one open), and finger.test.cjs (the speed page's own finger has a
# picture built at every turn of the screen, as a real touch has; on GitHub only where the change
# touches that page or this check, and every week in guards-weekly.yml). Then, with no argument,
# tool/vercel_build.sh run as Vercel runs it, with the real Flutter
# (.claude/guardrails/tests/test_vercel_build.py, VERCEL_BUILD_REAL_FLUTTER=1: both builds carry
# the server and the commit, the toolbar check finds a debug build), against a server that is not
# there: the page opens on 01 with nothing signed in. Then smoke.cjs opens what it built,
# build/web (or the build given), in Chromium: a first visit, a return, a deploy, the phones the
# WebAssembly build is not for, a phone on main's JavaScript-only deploy (fallback.cjs), and the
# scanned link's name page (name_page.cjs).
# Needs node, `@vercel/routing-utils` and the `playwright` package with its Chromium: installed beside
# this script (CI: npm install there), or on NODE_PATH (the cloud container's /opt/node-tools); and uv.
# usage: tool/web_smoke/run.sh [existing build/web, made with BUILD_COMMIT=<40 times "a">]   (from frontend/)
set -euo pipefail
cd "$(dirname "$0")/../.."
here=tool/web_smoke
if [ ! -d "$here/node_modules/playwright" ] && [ -z "${NODE_PATH:-}" ] \
  && [ -d /opt/node-tools/node_modules/playwright ]; then
  export NODE_PATH=/opt/node-tools/node_modules
fi
if ! node -e "require('@vercel/routing-utils')" 2>/dev/null \
  && ! (cd "$here" && node -e "require('@vercel/routing-utils')") 2>/dev/null; then
  echo "web-smoke: @vercel/routing-utils is missing (just web-smoke-setup installs it beside this script)" >&2
  exit 2
fi
finger=("$here/finger.test.cjs")
# Only a clear "nothing here changed" leaves it out.
if [ "${GITHUB_ACTIONS:-}" = true ] && base=$(../tool/change_base.py) && [ -n "$base" ] \
  && git diff --quiet "$base" -- lib/features/speed "$here/finger*" "$here/run.sh"; then
  echo "web-smoke: the speed page is unchanged: its finger is not checked"
  finger=()
fi
node --test "$here/routes.test.cjs" "$here/bootstrap.test.cjs" "$here/hung_socket.test.cjs" \
  "${finger[@]}" web_worker/fill.test.cjs
out="${1:-}"
if [ -z "$out" ]; then
  (cd .. && VERCEL_BUILD_REAL_FLUTTER=1 uv run --no-project python -m unittest discover \
    -s .claude/guardrails/tests -t .claude/guardrails/tests -p test_vercel_build.py)
  out=build/web
fi
node "$here/smoke.cjs" "$out"
