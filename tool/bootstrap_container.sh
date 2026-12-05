#!/usr/bin/env bash
# One command for a fresh cloud container (run as root, once): installs what
# docs/dev/environment.md lists (just, the Flutter pinned in frontend/pubspec.yaml in
# /opt/flutter-sdks/<version>, /opt/flutter and /usr/local/bin linked to it), starts Postgres and sets its password to
# `postgres`, then runs tool/setup_env.sh for this checkout. Safe to run again:
# it skips what is already there. About three minutes the first time (the
# Flutter download is 1.4 GB).
#
# usage: tool/bootstrap_container.sh [db_name]     (default: midnight_village_dev)
set -euo pipefail
db="${1:-midnight_village_dev}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUTTER_VERSION="$("$root/frontend/tool/flutter_pin.sh")"

export PATH="$HOME/.local/bin:$PATH"
command -v just >/dev/null || uv tool install rust-just
ln -sf "$(command -v just)" /usr/local/bin/just

# Each Flutter lives in /opt/flutter-sdks/<version> (tool/flutter_sdk.sh: fetched, checked,
# kept); /opt/flutter links to the pinned one. A Flutter unpacked straight into /opt/flutter
# before is moved there first, never removed, so one already pinned is not fetched again.
mkdir -p /opt/flutter-sdks
if [ -d /opt/flutter ] && [ ! -L /opt/flutter ]; then
  old="$(git -c safe.directory=/opt/flutter -C /opt/flutter describe --tags --exact-match 2>/dev/null || echo "unknown-$(date +%s)")"
  if [ ! -e "/opt/flutter-sdks/$old" ]; then
    mv /opt/flutter "/opt/flutter-sdks/$old"
    git config --global --add safe.directory "/opt/flutter-sdks/$old"
  fi
fi
pinned="$("$root/tool/flutter_sdk.sh" "$FLUTTER_VERSION")"
# still a folder: a copy of a version already kept (and checked) in /opt/flutter-sdks
if [ -d /opt/flutter ] && [ ! -L /opt/flutter ]; then rm -rf /opt/flutter; fi
ln -sfn "$pinned" /opt/flutter
# `flutter` and `dart` run the version the nearest pubspec pins (tool/flutter_shim.sh), so a
# worktree on another pin needs no PATH of its own. A copy, not a link into this checkout:
# no checkout's state can take Flutter away.
mkdir -p /usr/local/lib/midnight-village
install -m 755 "$root/tool/flutter_shim.sh" /usr/local/lib/midnight-village/flutter_shim.sh
ln -sf /usr/local/lib/midnight-village/flutter_shim.sh /usr/local/bin/flutter
ln -sf /usr/local/lib/midnight-village/flutter_shim.sh /usr/local/bin/dart

service postgresql start
su postgres -c "psql -qc \"ALTER USER postgres PASSWORD 'postgres'\""

cd "$root"
tool/setup_env.sh "$db"
echo "Ready: just check, just test, just flutter-test, just screens."
