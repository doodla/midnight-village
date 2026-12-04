#!/usr/bin/env bash
# `flutter` and `dart` in a container (tool/bootstrap_container.sh links both here): runs the
# Flutter that the nearest frontend/pubspec.yaml pins, from /opt/flutter-sdks/<version>
# (FLUTTER_SDKS), so each worktree gets its own pin with no PATH set by hand. Outside any
# checkout it runs /opt/flutter, the pinned one at bootstrap.
set -euo pipefail
name="$(basename "$0")"
case "$name" in flutter | dart) ;; *) name=flutter ;; esac
sdks="${FLUTTER_SDKS:-/opt/flutter-sdks}"
dir="$PWD"
pubspec=""
while :; do
  for candidate in "$dir/pubspec.yaml" "$dir/frontend/pubspec.yaml"; do
    if [ -f "$candidate" ] && grep -q '^environment:' "$candidate"; then
      pubspec="$candidate"
      break 2
    fi
  done
  [ "$dir" = / ] && break
  dir="$(dirname "$dir")"
done
if [ -n "$pubspec" ] && grep -q '^  flutter: *[0-9]' "$pubspec"; then
  here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
  version="$("$here/../frontend/tool/flutter_pin.sh" "$pubspec")"
  sdk="$sdks/$version"
  [ -x "$sdk/bin/$name" ] || {
    echo "$name: $pubspec pins Flutter $version, not in $sdks. Install it: tool/flutter_sdk.sh $version" >&2
    exit 1
  }
else
  sdk=/opt/flutter
fi
# tool/flutter_root.sh asks which SDK this would run.
if [ -n "${FLUTTER_SHIM_ROOT:-}" ]; then
  echo "$sdk"
  exit 0
fi
exec "$sdk/bin/$name" "$@"
