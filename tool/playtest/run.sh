#!/usr/bin/env bash
# Plays the named evenings (play.py) against the server serve.sh keeps up.
set -euo pipefail
cd "$(dirname "$0")/../.."
curl -sf --retry 90 --retry-delay 5 --retry-all-errors -o /dev/null "http://127.0.0.1:${PLAYTEST_API:-8011}/api/health/"
curl -sf --retry 90 --retry-delay 5 --retry-all-errors -o /dev/null "http://127.0.0.1:${PLAYTEST_WASM:-8012}/"
exec tool/heavy.py --name playtest -- uv run --quiet --no-project --with playwright==1.65.3 --with httpx==0.29.0 \
  python tool/playtest/play.py "$@"
