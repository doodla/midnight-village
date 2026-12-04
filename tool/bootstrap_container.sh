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

# Each Flutter lives in /opt/flutter-sdks/<version> (tool/flutter_sdk.sh), the pinned one
# fetched and checked first; only then is a Flutter unpacked straight into /opt/flutter
# before moved beside it, and /opt/flutter linked to the pinned one.
pinned="$("$root/tool/flutter_sdk.sh" "$FLUTTER_VERSION")"
if [ -d /opt/flutter ] && [ ! -L /opt/flutter ]; then
  old="$(git -c safe.directory=/opt/flutter -C /opt/flutter describe --tags --exact-match 2>/dev/null || echo unknown)"
  if [ -e "/opt/flutter-sdks/$old" ]; then rm -rf /opt/flutter; else mv /opt/flutter "/opt/flutter-sdks/$old"; fi
fi
ln -sfn "$pinned" /opt/flutter
# `flutter` and `dart` run the version the nearest pubspec pins (tool/flutter_shim.sh), so a
# worktree on another pin needs no PATH of its own.
ln -sf "$root/tool/flutter_shim.sh" /usr/local/bin/flutter
ln -sf "$root/tool/flutter_shim.sh" /usr/local/bin/dart

service postgresql start
su postgres -c "psql -qc \"ALTER USER postgres PASSWORD 'postgres'\""

cd "$root"
tool/setup_env.sh "$db"
echo "Ready: just check, just test, just flutter-test, just screens."
