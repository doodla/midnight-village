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
  got="$("$signer" verify --print-certs "$apk" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')"
  signers="$("$signer" verify --print-certs "$apk" | grep -c '^Signer #[0-9]* certificate SHA-256' || true)"
  if [ "$got" != "$want" ] || [ "$signers" != 1 ]; then
    echo "FAIL: $apk is signed by ${got:-nothing} ($signers signer(s)), not the release key $want (assetlinks.json). Fix: android/app/build.gradle.kts signs release builds with android/release-key/." >&2
    exit 1
  fi
  echo "ok: $apk is signed by the release key"
done
