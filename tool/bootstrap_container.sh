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
FLUTTER_VERSION="$(sed -n 's/^  flutter: *//p' "$root/frontend/pubspec.yaml")"

export PATH="$HOME/.local/bin:$PATH"
command -v just >/dev/null || uv tool install rust-just
ln -sf "$(command -v just)" /usr/local/bin/just

# Each Flutter lives in /opt/flutter-sdks/<version> (tool/flutter_sdk.sh); /opt/flutter is
# the pinned one. A Flutter unpacked straight into /opt/flutter before is moved there.
if [ -d /opt/flutter ] && [ ! -L /opt/flutter ]; then
  old="$(git -c safe.directory=/opt/flutter -C /opt/flutter describe --tags --exact-match 2>/dev/null || echo unknown)"
  mkdir -p /opt/flutter-sdks
  if [ -e "/opt/flutter-sdks/$old" ]; then rm -rf /opt/flutter; else mv /opt/flutter "/opt/flutter-sdks/$old"; fi
fi
ln -sfn "$("$root/tool/flutter_sdk.sh" "$FLUTTER_VERSION")" /opt/flutter
ln -sf /opt/flutter/bin/flutter /opt/flutter/bin/dart /usr/local/bin/
git config --global --add safe.directory "/opt/flutter-sdks/$FLUTTER_VERSION"

service postgresql start
su postgres -c "psql -qc \"ALTER USER postgres PASSWORD 'postgres'\""

cd "$root"
tool/setup_env.sh "$db"
echo "Ready: just check, just test, just flutter-test, just screens."
