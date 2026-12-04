#!/usr/bin/env bash
# `just try-it-check` ("Web page smoke" on GitHub): tool/vercel_build.sh run as Vercel runs
# it, with the real Flutter, its default app unchanged by the try-it step
# (.claude/guardrails/tests/test_try_it_build.py, TRY_IT_REAL_FLUTTER=1); then on what it
# built, build/web: the web smoke (run.sh), then the default's WebAssembly, `?classic`
# and the try-it links in Chromium (try_it.cjs).
# Needs what run.sh needs (`just web-smoke-setup`) and uv.
# usage: tool/web_smoke/try_it_run.sh   (run from frontend/)
set -euo pipefail
cd "$(dirname "$0")/../.."
(cd .. && TRY_IT_REAL_FLUTTER=1 uv run --no-project python -m unittest discover \
  -s .claude/guardrails/tests -t .claude/guardrails/tests -p test_try_it_build.py)
bash tool/web_smoke/run.sh build/web
if [ ! -d tool/web_smoke/node_modules/playwright ] && [ -z "${NODE_PATH:-}" ] \
  && [ -d /opt/node-tools/node_modules/playwright ]; then
  export NODE_PATH=/opt/node-tools/node_modules
fi
node tool/web_smoke/try_it.cjs build/web
