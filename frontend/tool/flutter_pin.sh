#!/usr/bin/env bash
# Prints the Flutter version frontend/pubspec.yaml pins (`environment:` -> `flutter: x.y.z`),
# the one place it is written. Fails, saying why, on anything else: no pin, a range, a
# second copy. Used by tool/vercel_build.sh, tool/bootstrap_container.sh and tool/flutter_shim.sh.
#
# usage: frontend/tool/flutter_pin.sh [pubspec | -]   (default: the pubspec beside this
#        folder; `-`: the pubspec's text on stdin, as tool/drawn_from.py reads a commit's)
set -euo pipefail
pubspec="${1:-$(dirname "${BASH_SOURCE[0]}")/../pubspec.yaml}"
if [ "$pubspec" = - ]; then
  text="$(cat)"
else
  [ -f "$pubspec" ] || { echo "flutter_pin: no $pubspec" >&2; exit 1; }
  text="$(cat "$pubspec")"
fi
found="$(printf '%s\n' "$text" | tr -d '\r' | awk '
  /^environment:[[:space:]]*(#.*)?$/ { inside = 1; next }
  /^[^[:space:]#]/ { inside = 0 }
  inside && /^[[:space:]]+flutter:/ {
    sub(/^[[:space:]]+flutter:[[:space:]]*/, ""); sub(/[[:space:]]*#.*$/, "")
    gsub(/["\047]/, ""); print
  }')"
count="$(printf '%s' "$found" | grep -c . || true)"
if [ "$count" != 1 ] || ! [[ "$found" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "flutter_pin: $pubspec must pin one exact Flutter under environment: (\`  flutter: <major>.<minor>.<patch>\`), found: '${found//$'\n'/, }'" >&2
  exit 1
fi
echo "$found"
