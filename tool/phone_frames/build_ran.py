"""Which build the phone really ran, read in its page once the app is up.

The app falls back to the JavaScript build by itself when the WebAssembly one fails to
start (frontend/web/flutter_bootstrap.js): a player keeps a game, but a run would then
measure another build than its name says. So a run whose phone ran another build than
run.sh asked for (`--build`) ends at its first opening, with no number.
"""

NAMES = {"wasm": "WebAssembly", "js": "JavaScript"}

# CanvasKit draws for the JavaScript build only, skwasm for the WebAssembly one only
# (page_probe.LIBRARY_MEMORY); after a fall back both may be there, and CanvasKit draws.
# `files`: when (ms) each of the app's program files was in, and its size as sent and
# unpacked (bytes).
RAN = r"""() => {
  const D = window.__pfOwed, files = {};
  for (const e of performance.getEntriesByType('resource')) {
    const name = new URL(e.name).pathname.split('/').pop();
    if (/\.wasm$|^main\.dart\.m?js$/.test(name))
      files[name] = {in_ms: Math.round(e.responseEnd), sent: e.encodedBodySize,
                     unpacked: e.decodedBodySize};
  }
  return {build: window.flutterCanvasKit ? 'js' : window._flutter_skwasmInstance ? 'wasm' : null,
          own_thread: !!D && D.asked > 0, files};
}"""


def said(ran):
    if not ran:
        return "the build that ran is not known (an old file)"
    where = "on a thread of its own" if ran["own_thread"] else "on the page's thread"
    return f"{NAMES.get(ran['build'], 'an unknown')} build ran, drawing {where}"


def other(ran, asked):
    """Why the run is not of the build `asked` for (wasm, js; "": any), or None."""
    if not asked or ran["build"] == asked:
        return None
    return (
        f"it is to measure the {NAMES[asked]} build, but the {said(ran)}"
        f" (files: {', '.join(sorted(ran['files'])) or 'none'}): no number of this run"
        " would be the asked build's. Fix: look for why the build did not start"
        " (`--dump`), or ask for the other one (PHONE_FRAMES_BUILD)"
    )
