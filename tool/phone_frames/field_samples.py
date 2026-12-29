"""Opt-in samples from the real quiet recorder in local phone-frames runs.

Use PHONE_FRAMES_DEFINES=FIELD_QUIET=true and --field-samples --out result.json.
The measured pages keep end-board and hidden summaries separately, in order.
Only the small numeric subset used for comparisons goes into result.raw.json.
"""

import json
import re
from urllib.parse import urlsplit

BEACON = "/api/observe/summary/"
_LOCAL = re.compile(r"https?://(?:127\.0\.0\.1|localhost|\[::1\])(?::([0-9]{1,5}))?/?")
_SCREENS = (
    "opening",
    "door",
    "join",
    "table",
    "deck",
    "yourCard",
    "nightBoard",
    "talk",
    "vote",
    "end",
    "elsewhere",
)
_VOTE = "POST /api/onuw/games/·/vote/"
_TAPS = tuple(
    f"vote tap {control}{suffix}"
    for control in ("main_button", "vote_slip")
    for suffix in ("", " " + _VOTE)
)
_LEGS = ("heard", "screen", "left", "answer", "applied", "shown", "total")


def add_option(parser):
    parser.add_argument(
        "--field-samples",
        action="store_true",
        help="keep local quiet-recorder samples in --out's raw JSON "
        "(build with PHONE_FRAMES_DEFINES=FIELD_QUIET=true)",
    )


def require_local(app, api):
    for origin in (app, api):
        match = _LOCAL.fullmatch(origin)
        if not match or not 0 < int(match[1] or 80) <= 65535:
            raise LookupError("--field-samples needs local --app and --api origins")


def is_beacon(url):
    return BEACON in url and urlsplit(url).path == BEACON


# Keep the Blob, not the decoded JSON, until after the measurements. Preserve
# the local send and its result. Neither pass can send a beacon to a live API.
_INSTALL = """([app, api, path, measure]) => {
  if (location.origin !== new URL(app).origin || window !== window.top) return;
  const expected = new URL(path, api).href;
  const send = navigator.sendBeacon?.bind(navigator);
  const samples = measure ? (window.__pfField = []) : null;
  // Previous builds send beacons. Keep paired runs comparable.
  if (send) navigator.sendBeacon = (url, body) => {
    if (new URL(url, location.href).href !== expected) return false;
    const ok = send(url, body);
    if (samples) samples.push(ok && body instanceof Blob && body.size <= 8192 ? body : null);
    return ok;
  };
  const fetch = window.fetch?.bind(window);
  if (fetch) window.fetch = (input, init) => {
    const url = new URL(input.url ?? input, location.href);
    if (url.pathname.startsWith(path)) {
      if (url.href !== expected) return Promise.reject(new Error('Non-local field URL'));
      const body = init?.body;
      if (samples) samples.push(body instanceof Blob && body.size <= 8192 ? body : null);
    }
    return fetch(input, init);
  };
}"""
_READ = """() => Promise.all((window.__pfField || [null]).splice(0).map(
    blob => blob ? blob.text().catch(() => null) : null))"""


async def install(page, args, measuring):
    if getattr(args, "field_samples", False):
        require_local(args.app, args.api)
        data = json.dumps([args.app, args.api, BEACON, measuring])
        await page.add_init_script(f"({_INSTALL})({data})")


def _count(value):
    if type(value) is not int or not 0 <= value <= 3_600_000:
        raise ValueError
    return value


def _frame(entry):
    kept = {k: _count(entry[k]) for k in ("frames", "over_50", "over_100")}
    if not kept["frames"] or not kept["over_100"] <= kept["over_50"] <= kept["frames"]:
        raise ValueError
    return kept


def _tap(entry):
    n = _count(entry["n"])
    if not n or _count(entry.get("idle", 0)) > n:
        raise ValueError
    kept = {"n": n}
    if "idle" in entry:
        kept["idle"] = entry["idle"]
    for name in _LEGS:
        if name not in entry:
            continue
        times = entry[name]
        if not isinstance(times, list) or len(times) > min(n, 16):
            raise ValueError
        if any(type(t) not in (int, float) or not 0 <= t <= 3_600_000 for t in times):
            raise ValueError
        kept[name] = times
    return kept


def fallback(env):
    """Only a CanvasKit start after Wasm failed can carry a fallback marker."""
    value = env.get("fallback")
    if value is not None and (
        env["renderer"] != "canvaskit" or value != "wasm_start_failed"
    ):
        raise ValueError("invalid renderer fallback")
    return value


def _both_vote_edges(changes):
    """Same single voting interval as the owner's report. Keep no labels."""
    edges = []
    for label, record in changes.items():
        edge = label.partition(" (")[0]
        if "vote" in edge.split(" > "):
            edges.append((edge, _count(record["n"])))
    return sorted(edges) == [("talk > vote", 1), ("vote > end", 1)]


def sanitize(summary):
    """Reject invalid evidence. Rebuild every label from a closed list."""
    try:
        env = summary["env"]
        if (
            type(summary["v"]) is not int
            or summary["v"] != 1
            or summary["end"] not in ("end_board", "hidden", "disconnect")
            or env["renderer"] not in ("skwasm", "canvaskit")
            or type(env["isolated"]) is not bool
        ):
            return None
        result = {
            "end": summary["end"],
            "renderer": env["renderer"],
            "isolated": env["isolated"],
            "fallback": fallback(env),
            "both_vote_edges": _both_vote_edges(summary.get("screens", {})),
        }
        for key, allowed, clean in (
            ("frames", _SCREENS, _frame),
            ("taps", _TAPS, _tap),
        ):
            data = summary[key]
            if not isinstance(data, dict):
                return None
            result[key] = {k: clean(data[k]) for k in allowed if k in data}
        for key, allowed, counts in (
            (
                "vote_transport",
                ("pick", "lock"),
                ("socket", "accepted", "fallback", "http"),
            ),
            ("lost_taps", ("vote", "ready", "ack", "choose"), ("lost", "landed")),
            ("failed", (_VOTE,), ("no_answer", "server_error")),
        ):
            data = summary.get(key, {})
            if not isinstance(data, dict):
                return None
            for label in allowed:
                if label in data:
                    bucket = data[label]
                    if not isinstance(bucket, dict):
                        return None
                    kept = {k: _count(bucket[k]) for k in counts if k in bucket}
                    if kept:
                        result.setdefault(key, {})[label] = kept
        return result
    except (KeyError, ValueError, TypeError, AttributeError) as _:
        return None


async def collect(page, rec):
    samples = rec["field_samples"] = []
    commits = set()
    raw = await page.evaluate(_READ)
    seen = set()
    retries = 0
    for body in raw:
        try:
            summary = json.loads(body)
            clean = sanitize(summary)
        except (ValueError, TypeError, RecursionError) as _:
            continue
        if clean is not None:
            key = summary.get("delivery_id")
            if isinstance(key, str) and re.fullmatch("[0-9a-f]{32}", key):
                if key in seen:
                    retries += 1
                    continue
                seen.add(key)
            samples.append(clean)
            commit = summary.get("commit")
            if isinstance(commit, str) and re.fullmatch("[a-fA-F0-9]{7,40}", commit):
                commits.add(commit.lower())
            else:
                commits.add(None)
    rec["field_samples_invalid"] = len(raw) - retries - len(samples)
    if len(commits) == 1 and None not in commits and not rec["field_samples_invalid"]:
        rec["field_commit"] = commits.pop()
