#!/usr/bin/env bash
# `just phone-frames [args for phone_frames.py]`: a whole game on a slowed phone,
# every screen, transition and tap measured against budgets (phone_frames.py).
# Starts its own backend (`just harness-serve`), builds the release web app players get
# for it (as frontend/tool/vercel_build.sh; PHONE_FRAMES_BUILD=js: the JavaScript build
# alone), serves it, plays with a headless Chrome phone and three bots, and stops what it
# started. build_kind.sh says which build and holds its settings (PHONE_FRAMES_BUILD,
# PHONE_FRAMES_FLAGS, PHONE_FRAMES_HEADERS).
# A build is kept in frontend/build/phone_frames/ and reused while what it is built
# from (lib, web, assets, the pubspec, the app's service worker, vercel.json: their content,
# not the commit) and the backend port are the same (PHONE_FRAMES_PORT pins the port; PHONE_FRAMES_REBUILD=1 forces a build).
# PHONE_FRAMES_FRONTEND=<a frontend folder> measures another checkout's app, and
# PHONE_FRAMES_BACKEND=<a checkout> serves another checkout's server
# (`just speed-verdict` uses both: one checkout per side).
# PHONE_FRAMES_DEFINES="NAME=value ..." adds --dart-define's. Defines and flags are in the
# build's stamp, and name its folder when they are not the default's
# (frontend/build/phone_frames_<hash>/, beside the plain one); headers are not: they do
# not change the build.
# With the build goes what the live host makes of it (the app's own service worker, the
# compressed files: pack.cjs), once per build. A game's phone keeps no worker; `--openings`
# measures opening the app instead, first visits and repeat ones
# (tool/chrome_bench/openings.py takes the other arguments).
# `--deal-effects` (`just deal-effects`) plays to the deal and tells which graphics
# programs it still had to build (deal_effects.py).
# It stops everything it started when it ends, however it ends.
# Not in the required checks: it needs Chrome, a web build and a few minutes.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
case " $* " in
  # The moments, from the script itself: nothing to build or serve.
  *" --list "*) exec uv run --quiet --no-project "$root/tool/phone_frames/script.py" "$@" ;;
esac
front=$(cd "${PHONE_FRAMES_FRONTEND:-$root/frontend}" && pwd)
# The words the bench looks for are $front's own, by copy key (app_words.py): a key it
# lacks stops the run here, before anything is built or started.
uv run --quiet --no-project python -I "$root/tool/phone_frames/app_words.py" "$front" || exit 2
app_server() { uv run --quiet --no-project python -I "$root/tool/phone_frames/app_server.py" "$@"; }
. "$root/tool/phone_frames/build_kind.sh"
app_server check "$headers" || exit 2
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
work=$(mktemp -d)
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
web="$front/build/$folder/web"
packed="$front/build/$folder/packed"
inputs=(lib web pubspec.yaml pubspec.lock assets vercel.json)
# An app from before 5 Dec 2026 has no worker of its own to give its build.
[ ! -d "$front/web_worker" ] || inputs+=(web_worker)
tree=$(cd "$front" && git rev-parse "${inputs[@]/#/HEAD:./}" | sha1sum | cut -c1-12)
# The link a table's QR carries: one origin, never visited, so two films draw one QR
# (the page's own origin has this run's free port in it).
link=http://phone-frames.invalid
# What is not committed, by content: git's own diff, then each new file's sum and name.
# What has no sum (a link to nothing, a git folder of its own) could change unseen: the
# time stands in for it, so no kept build matches.
uncommitted() {
  git diff HEAD --binary --no-ext-diff --no-textconv -- "${inputs[@]}" &&
    git ls-files --others --exclude-standard -z -- "${inputs[@]}" | xargs -0 -r sha1sum || {
    echo "[phone-frames] a new entry cannot be read (named above): the app is built every run until it is gone" >&2
    date +%s%N
  }
}
edits=$(cd "$front" && uncommitted | sha1sum | cut -c1-8)
# How it is packed is a part of it too.
packer=$(sha1sum < "$root/tool/phone_frames/pack.cjs" | cut -c1-8)
stamp="$tree-$edits-$packer-$api_port-$link-$kind"
if [ "${PHONE_FRAMES_REBUILD:-}" = 1 ] || [ "$(cat "$web/.phone_frames" 2>/dev/null)" != "$stamp" ]; then
  echo "[phone-frames] building the web app (release, the $build build) for it"
  rm -rf "$web"
  (cd "$front" && flutter build web "${flags[@]}" --release --dart-define=ENV=prod \
    --dart-define=API_ORIGIN="http://127.0.0.1:$api_port" --dart-define=BUILD_COMMIT= \
    --dart-define=PUBLIC_ORIGIN="$link" \
    ${defines[@]+"${defines[@]}"} \
    --output "$web" > "$work/build.log" 2>&1) || { tail -30 "$work/build.log"; exit 2; }
  # As frontend/tool/vercel_build.sh, then as the live host answers.
  [ ! -d "$front/web_worker" ] || node "$front/web_worker/fill.cjs" "$web"
  node "$root/tool/phone_frames/pack.cjs" "$web" "$front/vercel.json" "$packed"
  echo "$stamp" > "$web/.phone_frames"
fi

openings=""
case " $* " in *" --openings "*) openings=1 ;; esac
if [ -z "$openings" ]; then
  uv run --quiet --no-project python -I "$root/tool/phone_frames/app_server.py" serve "$packed" "$app_port" "$headers" &
  server=$!
fi

for _ in $(seq 1 120); do
  curl -sf "http://127.0.0.1:$api_port/api/health/" > /dev/null && break
  sleep 1
done

chrome=""
for c in /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser; do
  [ -x "$c" ] && chrome=$c && break
done
cd "$root"
with=(--with playwright==1.65.3 --with pillow==12.3.0)
if [ -n "$openings" ]; then
  # It serves the packed build itself, over the phone's line.
  uv run --quiet --no-project "${with[@]}" python tool/chrome_bench/openings.py \
    --build "$build" --thread "$thread" --packed "$packed" --headers "$headers" --port "$app_port" --api "http://127.0.0.1:$api_port" \
    ${chrome:+--chrome "$chrome"} "$@"
  exit
fi
play=phone_frames.py
case " $* " in *" --deal-effects "*) play=deal_effects.py ;; esac
PHONE_FRAMES_FRONTEND=$front uv run --quiet --no-project "${with[@]}" --with httpx==0.29.0 python "tool/phone_frames/$play" \
  --build "$build" --thread "$thread" --api "http://127.0.0.1:$api_port" --app "http://127.0.0.1:$app_port" \
  ${chrome:+--chrome "$chrome"} "$@"
