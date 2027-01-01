#!/usr/bin/env bash
# Plays the named evenings (play.py) against the server serve.sh keeps up.
# PLAYTEST_TOOL=quick_taps: that file instead, with its own arguments.
set -euo pipefail
cd "$(dirname "$0")/../.."
curl -sf --retry 90 --retry-delay 5 --retry-all-errors -o /dev/null "http://127.0.0.1:${PLAYTEST_API:-8011}/api/health/"
curl -sf --retry 90 --retry-delay 5 --retry-all-errors -o /dev/null "http://127.0.0.1:${PLAYTEST_WASM:-8012}/"
chrome=""
for c in /usr/bin/google-chrome /usr/bin/chromium /opt/pw-browsers/chromium; do
  [ -x "$c" ] && [ ! -d "$c" ] && chrome=$c && break
done
exec tool/heavy.py --name playtest -- uv run --quiet --no-project --with playwright==1.65.3 --with httpx==0.29.0 --with pillow==12.3.0 \
  python "tool/playtest/${PLAYTEST_TOOL:-play}.py" \
  ${chrome:+--chrome "$chrome"} "$@"
