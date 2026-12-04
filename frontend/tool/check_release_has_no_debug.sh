#!/usr/bin/env bash
# Fails if the /debug toolbar is in a web build made with NO --dart-define at all (what a
# forgotten flag gives): the safe state is the default, a bare build is prod. The build is
# the deployed one, WebAssembly and JavaScript (tool/vercel_build.sh).
# With a directory argument it checks that already-built output instead of building one
# (the Vercel build passes build/web).
# The check looks for ONE marker, `debugToolbarShipMarker`, a constant that lives in the
# toolbar's source and ships only with it; env_default_test.dart keeps it there. It is in
# every file of the output, main.dart.js and main.dart.wasm alike: a debug build has it in
# both (.claude/guardrails/tests/test_vercel_build.py, with the real Flutter).
set -euo pipefail
cd "$(dirname "$0")/.."
MARKER="$(sed -n "s/^const String debugToolbarShipMarker = '\\(.*\\)';/\\1/p" \
  lib/features/debug/presentation/debug_toolbar_screen.dart)"
if [ -z "$MARKER" ]; then
  echo "FAIL: debugToolbarShipMarker is gone from the toolbar source; the check has nothing to look for" >&2
  exit 1
fi
OUT="${1:-}"
if [ -z "$OUT" ]; then
  OUT="$(mktemp -d)"
  flutter build web --wasm --release --no-web-resources-cdn --output "$OUT" >/dev/null
fi
if [ ! -f "$OUT/main.dart.js" ]; then
  echo "FAIL: $OUT/main.dart.js is missing, so there is no build to check" >&2
  exit 1
fi
if [ -f "$OUT/main.dart.mjs" ] && [ ! -f "$OUT/main.dart.wasm" ]; then
  echo "FAIL: $OUT/main.dart.wasm is missing beside main.dart.mjs, so its build is not all here to check" >&2
  exit 1
fi
if grep -rqF -- "$MARKER" "$OUT"; then
  echo "FAIL: this web build contains the debug toolbar" >&2
  exit 1
fi
echo "ok: no debug toolbar in this web build"
