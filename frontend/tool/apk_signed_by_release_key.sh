#!/usr/bin/env bash
# Fails unless every APK given is signed by the release key whose certificate fingerprint
# frontend/web/.well-known/assetlinks.json carries (the key is public on purpose:
# android/release-key/README.md). Reads fingerprints only, never the key. Needs apksigner
# (Android build-tools; ANDROID_HOME or apksigner on PATH).
#
# usage: tool/apk_signed_by_release_key.sh <apk>...
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$#" -gt 0 ] || { echo "usage: tool/apk_signed_by_release_key.sh <apk>..." >&2; exit 2; }
signer="$(command -v apksigner || ls -1 "${ANDROID_HOME:-/nonexistent}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1 || true)"
[ -n "$signer" ] || { echo "FAIL: no apksigner (install Android build-tools, set ANDROID_HOME)" >&2; exit 1; }
want="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["target"]["sha256_cert_fingerprints"][0])' web/.well-known/assetlinks.json |
  tr -d ':' | tr 'A-F' 'a-f')"
for apk in "$@"; do
  # Every certificate apksigner names, whatever its line looks like: `Signer #1 ...`,
  # `V2 Signer: ...` (GitHub's build-tools print one line per signing scheme), or
  # `Signer (minSdkVersion=..) ...`. All must be the one release key. (Certificates of a
  # public key: nothing secret is printed.)
  if ! said="$("$signer" verify --print-certs "$apk" 2>&1)"; then
    printf 'FAIL: %s does not verify (%s):\n%s\n' "$apk" "$signer" "$said" >&2
    exit 1
  fi
  keys="$(printf '%s\n' "$said" | sed -n 's/^.*[Ss]igner.* certificate SHA-256 digest: *//p' | tr 'A-F' 'a-f' | sort -u)"
  if [ "$keys" != "$want" ]; then
    printf 'FAIL: %s is signed by [%s], not the release key %s (assetlinks.json) alone. Fix: android/app/build.gradle.kts signs release builds with android/release-key/. apksigner (%s) said:\n%s\n' \
      "$apk" "${keys//$'\n'/, }" "$want" "$signer" "$said" >&2
    exit 1
  fi
  echo "ok: $apk is signed by the release key"
done
