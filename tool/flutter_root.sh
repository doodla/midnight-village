#!/usr/bin/env bash
# Prints the folder of the Flutter SDK that `flutter` runs here: through tool/flutter_shim.sh
# (a container: the one the nearest pubspec pins), or the SDK the `flutter` on PATH lives in.
set -euo pipefail
found="$(command -v flutter)" || { echo "flutter_root: no flutter on PATH" >&2; exit 1; }
real="$(readlink -f "$found")"
if [ "$(basename "$real")" = flutter_shim.sh ]; then
  FLUTTER_SHIM_ROOT=1 exec "$real"
fi
dirname "$(dirname "$real")"
