"""Which build the phone really ran, read in its page once the app is up.

The app falls back to the JavaScript build by itself when the WebAssembly one fails to
start (frontend/web/flutter_bootstrap.js): a player keeps a game, but a run would then
measure another build than its name says. The WebAssembly build also draws on the page's
own thread when the page is served without its two headers (build_kind.sh). So a run whose
phone ran another build than run.sh asked for (`--build`), or drew on another thread
(`--thread own`; `any` when PHONE_FRAMES_HEADERS changed the headers), ends at its first
opening, with no number.
"""

NAMES = {"wasm": "WebAssembly", "js": "JavaScript"}

# CanvasKit draws for the JavaScript build only, skwasm for the WebAssembly one only
# (page_probe.LIBRARY_MEMORY); after a fall back both may be there, and CanvasKit draws.
# `files`: when (ms) each of the app's program files was in, and its size as sent and
# unpacked (bytes). A page that has just started anew (a screen reader switched on) has no
# engine yet, then one that was asked for no picture: read then, it would look like a page
# that draws on its own thread. So it is given up to `most` ms (10 s) to ask for one.
RAN = r"""async (most) => {
  const early = () => {
    if (window.flutterCanvasKit) return false;
    const engine = window._flutter_skwasmInstance, D = window.__pfOwed;
    if (!engine) return true;
    const shared = typeof SharedArrayBuffer !== 'undefined'
      && engine.wasmMemory?.buffer instanceof SharedArrayBuffer;
    return !!shared && !(D && D.asked > 0);
  };
  const until = Date.now() + (most ?? 10000);
  while (early() && Date.now() < until) await new Promise((r) => setTimeout(r, 50));
  const D = window.__pfOwed, files = {};
  for (const e of performance.getEntriesByType('resource')) {
    const name = new URL(e.name).pathname.split('/').pop();
    if (/\.wasm$|^main\.dart\.m?js$/.test(name))
      files[name] = {in_ms: Math.round(e.responseEnd), sent: e.encodedBodySize,
                     unpacked: e.decodedBodySize};
  }
  return {build: window.flutterCanvasKit ? 'js' : window._flutter_skwasmInstance ? 'wasm' : null,
          own_thread: !!D && D.asked > 0, isolated: !!window.crossOriginIsolated, files};
}"""


def said(ran):
    if not ran:
        return "the build that ran is not known (an old file)"
    where = "on a thread of its own" if ran["own_thread"] else "on the page's thread"
    return f"{NAMES.get(ran['build'], 'an unknown')} build ran, drawing {where}"


def other(ran, asked, thread="any"):
    """Why the run is not of the build `asked` for (wasm, js; "": any), or None."""
    if not asked:
        return None
    if ran["build"] != asked:
        fix = (
            "look for why the build did not start (`--dump`), or ask for the other one"
            " (PHONE_FRAMES_BUILD)"
        )
    elif asked == "wasm" and thread == "own" and not ran["own_thread"]:
        fix = (
            "its drawing thread was not heard: see page_probe.OWING"
            if ran["isolated"]
            else "the page came without the headers of build_kind.sh: see app_server.py"
        )
    else:
        return None
    return (
        f"it is to measure the {NAMES[asked]} build, but the {said(ran)}"
        f" (files: {', '.join(sorted(ran['files'])) or 'none'}): no number of this run"
        f" would be the asked build's. Fix: {fix}"
    )
