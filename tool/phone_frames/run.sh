#!/usr/bin/env bash
# `just phone-frames [args for phone_frames.py]`: a whole game on a slowed phone,
# every screen, transition and tap measured against budgets (phone_frames.py).
# Starts its own backend (`just harness-serve`), builds the release web app as the
# deploy does and serves it, plays with a headless Chrome phone and three bots, and
# stops what it started.
# Which build (app_server.py's `plan`, from the measured checkout's own files): the
# default as deployed, the flags of frontend/tool/vercel_build.sh's `flutter build web`
# line and each path's headers as frontend/vercel.json gives them.
# PHONE_FRAMES_FLAGS="..." / PHONE_FRAMES_HEADERS="Name: value; Name: value" replace the
# flags / the headers when set; set empty, there are none (flags split at spaces, no
# quotes; a header value cannot hold `;`; such headers go on every response).
# PHONE_FRAMES_FLAGS= PHONE_FRAMES_HEADERS= is the JavaScript build with CanvasKit.
# It says which before it builds; the run says what the page opened as.
# A build is kept in frontend/build/phone_frames_<hash>/ (the hash: its defines and
# flags) and reused while what it is built from (lib, web, assets, the pubspec:
# their content, not the commit) and the backend port are the same
# (PHONE_FRAMES_PORT pins the port; PHONE_FRAMES_REBUILD=1 forces a build). Headers
# are not in it: they do not change the build.
# PHONE_FRAMES_FRONTEND=<a frontend folder> measures another checkout's app, and
# PHONE_FRAMES_BACKEND=<a checkout> serves another checkout's server
# (`just speed-verdict` uses both: one checkout per side).
# PHONE_FRAMES_DEFINES="NAME=value ..." adds --dart-define's.
# docs/dev/chrome-performance.md, "The builds".
# It stops everything it started when it ends, however it ends.
# Not in the required checks: it needs Chrome, a web build and a few minutes.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
case " $* " in
  # The moments, from the script itself: nothing to build or serve.
  *" --list "*) exec uv run --quiet --no-project "$root/tool/phone_frames/script.py" "$@" ;;
esac
front=${PHONE_FRAMES_FRONTEND:-$root/frontend}
app_server() { uv run --quiet --no-project python -I "$root/tool/phone_frames/app_server.py" "$@"; }
work=$(mktemp -d)
said=$(app_server plan "$front" "$work/headers.json") || { echo "$said"; rm -rf "$work"; exit 2; }
build_flags=${said%%$'\n'*}
echo "[phone-frames] ${said#*$'\n'}"
free() { uv run --quiet --no-project python -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
# The backend's own port, a free one, so two runs never meet on one backend
# (the build names its server: a new port is a new build unless pinned).
api_port=${PHONE_FRAMES_PORT:-$(free)}
app_port=$(free)
# The backend's own database, made fresh for this run and dropped after it: a seeded
# table (phone_frames.py's --seed) then takes the same code, so the same QR and
# badges, every run, and two runs at once never share one.
db=midnight_village_harness_pf_$api_port
back=${PHONE_FRAMES_BACKEND:-$root}
backend=""
server=""
# Stops what this run started (done, failed, Ctrl-C or killed): the backend's
# whole process group (just, uv, runserver) by its own pid, with a hard kill
# after a short grace, and the app's file server. Nothing else.
cleanup() {
  if [ -n "$backend" ] && kill -0 -- "-$backend" 2>/dev/null; then
    kill -TERM -- "-$backend" 2>/dev/null || true
    for _ in $(seq 1 50); do
      kill -0 -- "-$backend" 2>/dev/null || break
      sleep 0.1
    done
    kill -KILL -- "-$backend" 2>/dev/null || true
  fi
  if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; fi
  if [ -n "$backend" ]; then
    (cd "$back/backend" && { [ ! -f .env ] || { set -a; . ./.env; set +a; }; } &&
      PGPASSWORD="${DB_PASSWORD:-}" dropdb --if-exists -h "${DB_HOST:-localhost}" \
        -p "${DB_PORT:-5432}" ${DB_USER:+-U "$DB_USER"} "$db") ||
      echo "[phone-frames] $db was not dropped: the next run on port $api_port drops it"
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

echo "[phone-frames] backend on $api_port"
# Job control on: the backend gets a process group of its own (its pid).
set -m
(cd "$back" && HARNESS_PORT=$api_port HARNESS_DB_NAME=$db exec just harness-serve > "$work/backend.log" 2>&1) &
backend=$!
set +m

# PHONE_FRAMES_DEFINES="NAME=value ...": more --dart-define's for the build, e.g.
# FIELD_QUIET=true for the live app's quiet field recorder (a build here has no
# commit, so it is off unless asked: lib/design_system/perf/field_start.dart).
defines=()
for define in ${PHONE_FRAMES_DEFINES:-}; do defines+=("--dart-define=$define"); done
flags=()
for flag in $build_flags; do flags+=("$flag"); done
kind="${PHONE_FRAMES_DEFINES:-}|flags:${flags[*]}"
web="$front/build/phone_frames_$(printf '%s' "$kind" | sha1sum | cut -c1-8)/web"
inputs=(lib web pubspec.yaml pubspec.lock assets)
tree=$(cd "$front" && git rev-parse "${inputs[@]/#/HEAD:./}" | sha1sum | cut -c1-12)
# The link a table's QR carries: one origin, never visited, so two films draw one QR
# (the page's own origin has this run's free port in it).
link=http://phone-frames.invalid
stamp="$tree-$(git -C "$front" status --porcelain -- "${inputs[@]}" | sha1sum | cut -c1-8)-$api_port-$link-$kind"
if [ "${PHONE_FRAMES_REBUILD:-}" = 1 ] || [ "$(cat "$web/.phone_frames" 2>/dev/null)" != "$stamp" ]; then
  echo "[phone-frames] building the web app for it"
  rm -rf "$web"
  (cd "$front" && flutter build web ${flags[@]+"${flags[@]}"} --release --dart-define=ENV=prod \
    --dart-define=API_ORIGIN="http://127.0.0.1:$api_port" --dart-define=BUILD_COMMIT= \
    --dart-define=PUBLIC_ORIGIN="$link" \
    ${defines[@]+"${defines[@]}"} \
    --output "$web" > "$work/build.log" 2>&1) || { tail -30 "$work/build.log"; exit 2; }
  echo "$stamp" > "$web/.phone_frames"
fi

uv run --quiet --no-project python -I "$root/tool/phone_frames/app_server.py" serve "$web" "$app_port" "$work/headers.json" &
server=$!

for _ in $(seq 1 120); do
  curl -sf "http://127.0.0.1:$api_port/api/health/" > /dev/null && break
  sleep 1
done

chrome=""
for c in /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser; do
  [ -x "$c" ] && chrome=$c && break
done
cd "$root"
uv run --quiet --no-project --with playwright==1.65.3 --with httpx==0.29.0 --with pillow==12.3.0 python tool/phone_frames/phone_frames.py \
  --api "http://127.0.0.1:$api_port" --app "http://127.0.0.1:$app_port" \
  ${chrome:+--chrome "$chrome"} "$@"
