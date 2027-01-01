# shellcheck shell=bash
# Which build `just phone-frames` measures, read by run.sh (sourced): the one players get
# unless asked. Sets `flags` (for `flutter build web`), `headers` (app_server.py sends
# them), `thread` (where the phone must draw: build_ran.py), `folder` (the build's, under
# frontend/build/) and `kind` (in its stamp).
#
# PHONE_FRAMES_BUILD=wasm (the default): the WebAssembly build, drawing on its own thread.
# PHONE_FRAMES_BUILD=js: the JavaScript build alone, what a browser that cannot run the
# other one gets. Both take the live build's flags (frontend/tool/vercel_build.sh) and are
# served with its two headers (frontend/vercel.json: without them the WebAssembly build
# draws on the page's own thread).
# PHONE_FRAMES_FLAGS="..." adds flags, split at spaces, no quotes (e.g. --no-strip-wasm).
# PHONE_FRAMES_HEADERS="Name: value; Name: value" replaces the headers; empty sends none.
# The WebAssembly build may then draw on the page's thread; with its own headers it must not.
isolated="Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"
headers=${PHONE_FRAMES_HEADERS-$isolated}
thread=own
if [ "$headers" != "$isolated" ]; then thread=any; fi
build=${PHONE_FRAMES_BUILD:-wasm}
case "$build" in
  wasm) flags=(--wasm --no-web-resources-cdn) ;;
  js) flags=(--no-web-resources-cdn) ;;
  *)
    echo "[phone-frames] PHONE_FRAMES_BUILD is wasm (the build players get) or js, not '$build'" >&2
    exit 2
    ;;
esac
for flag in ${PHONE_FRAMES_FLAGS:-}; do
  case " ${flags[*]} " in *" $flag "*) ;; *) flags+=("$flag") ;; esac
done
kind="flags:${flags[*]}|${PHONE_FRAMES_DEFINES:-}"
folder=phone_frames
if [ "$kind" != "flags:--wasm --no-web-resources-cdn|" ]; then
  folder="phone_frames_$(printf '%s' "$kind" | sha1sum | cut -c1-8)"
fi
