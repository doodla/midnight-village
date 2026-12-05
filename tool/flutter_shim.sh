#!/usr/bin/env bash
# `flutter` and `dart` in a container: tool/bootstrap_container.sh copies this file to
# /usr/local/lib/midnight-village/ and links both names to the copy, so no checkout's state
# can take Flutter away. It runs the Flutter that the nearest checkout's
# frontend/pubspec.yaml pins, read by that checkout's own frontend/tool/flutter_pin.sh,
# from /opt/flutter-sdks/<version> (FLUTTER_SDKS): each worktree gets its own pin with no
# PATH set by hand. Outside any checkout it runs /opt/flutter, the pin at bootstrap.
set -euo pipefail
name="$(basename "$0")"
case "$name" in flutter | dart) ;; *) name=flutter ;; esac
sdks="${FLUTTER_SDKS:-/opt/flutter-sdks}"
# The nearest project decides, even one without a pin (an older commit, checked out
# inside another worktree): that one runs /opt/flutter, never an outer checkout's pin.
reader=""
dir="$PWD"
while :; do
  for frontend in "$dir" "$dir/frontend"; do
    if [ -f "$frontend/pubspec.yaml" ]; then
      pubspec="$frontend/pubspec.yaml"
      [ -f "$frontend/tool/flutter_pin.sh" ] && reader="$frontend/tool/flutter_pin.sh"
      break 2
    fi
  done
  [ "$dir" = / ] && break
  dir="$(dirname "$dir")"
done
if [ -n "$reader" ]; then
  version="$(bash "$reader" "$pubspec")" || exit 1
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
# An SDK whose own bin/flutter is this shim would run it for ever.
if [ "$(readlink -f "$sdk/bin/$name")" = "$(readlink -f "${BASH_SOURCE[0]}")" ]; then
  echo "$name: $sdk/bin/$name is this shim, not a Flutter" >&2
  exit 1
fi
exec "$sdk/bin/$name" "$@"
