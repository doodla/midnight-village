#!/usr/bin/env bash
# The experiment's server and files, until Ctrl-C: a backend of its own on a database made
# fresh and dropped at the end, and serve.py in front of both.
#   tool/village_front/up.sh [--net none|table]
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tool/village_front/ports.sh"
db=midnight_village_harness_dream1
"$root/tool/ensure_env.sh"
backend=""
files=""
cleanup() {
  trap - EXIT INT TERM
  if [ -n "$files" ]; then kill "$files" 2>/dev/null || true; fi
  if [ -n "$backend" ]; then
    kill -TERM -- "-$backend" 2>/dev/null || true
    for _ in $(seq 1 50); do kill -0 -- "-$backend" 2>/dev/null || break; sleep 0.1; done
    kill -KILL -- "-$backend" 2>/dev/null || true
  fi
  set -a
  . "$root/backend/.env"
  set +a
  PGPASSWORD="${DB_PASSWORD:-}" dropdb --if-exists -h "${DB_HOST:-localhost}" \
    -p "${DB_PORT:-5432}" ${DB_USER:+-U "$DB_USER"} "$db"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
set -m
(cd "$root" && HARNESS_PORT=$api_port HARNESS_DB_NAME=$db exec just harness-serve) &
backend=$!
uv run --quiet --no-project python -I "$root/tool/village_front/serve.py" \
  "$root/frontend/build/village_front/packed" "$root/frontend/web/village_front.html" "$@" &
files=$!
set +m
wait "$files"
