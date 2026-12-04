#!/usr/bin/env bash
# Puts Flutter <version> (stable) in $FLUTTER_SDKS/<version> (default /opt/flutter-sdks),
# where tool/drawn_from.py finds a Flutter other than the one on PATH: a hand-over draws
# main with the Flutter main pins and the change with its own. Skips one already there.
# About three minutes (the download is 1.4 GB).
#
# usage: tool/flutter_sdk.sh <version>     (e.g. 3.38.10; the pin is in frontend/pubspec.yaml)
set -euo pipefail
version="${1:?usage: tool/flutter_sdk.sh <version>}"
sdks="${FLUTTER_SDKS:-/opt/flutter-sdks}"
dest="$sdks/$version"
[ -x "$dest/bin/flutter" ] && { echo "$dest"; exit 0; }
mkdir -p "$sdks"
work="$(mktemp -d "$sdks/.unpacking-XXXXXX")"
trap 'rm -rf "$work"' EXIT
curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${version}-stable.tar.xz" |
  tar -xJ -C "$work"
git config --global --add safe.directory "$dest"
mv "$work/flutter" "$dest"
echo "$dest"
