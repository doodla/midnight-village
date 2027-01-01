"""Page-level Web Vitals in a disposable, local phone-frames context.

Use the official library, including its interaction grouping and finalization
on hide. Keep only numbers and a coarse LCP source. A measured page is one
synthetic visit. The field thresholds use the 75th percentile of real visits.
https://web.dev/articles/vitals
"""

import hashlib
import json
import math
from pathlib import Path

import field_samples

VERSION = "6.2.3"
DIGEST = "1e5e9b9af6b8d71cfef508e5a869c53b4cf2bbccad8c9b5ac664c34e93f6151a"
INTRO = """(() => {
 if (top !== window || location.origin !== ORIGIN || location.pathname==='/__mv_vitals_result__') return;
 const view = {lcp_ms:null, cls:null, inp_ms:null, target:null, restored:false, hides:0, eligible:document.visibilityState==="visible"};
"""
CAPTURE = r"""
 const use = {reportAllChanges:true};
 // Don't retain CSS selectors, URLs, input, timestamps, IDs or observation entries.
 webVitals.onINP(m=>{view.inp_ms=m.value},use);
 webVitals.onCLS(m=>{view.cls=m.value},use);
 webVitals.onLCP(m=>{
   view.lcp_ms=m.value;
   const e=m.entries.at(-1)?.element;
   view.target=!e?'unknown':e.closest('#launch')?'launch':e.closest('#mv-name')?'form':'other';
 },use);
 addEventListener('pageshow',e=>{if(e.persisted)view.restored=true},true);
 document.addEventListener('visibilitychange', e=>{
   if (e.isTrusted && document.visibilityState==='hidden'){
     ++view.hides;
     if (view.hides===1 && window.__mvEnding) sessionStorage.setItem('__mv_lab_vitals__',JSON.stringify(view));
   }
 });
 window.__mvReadVitals = () => ({...view});
})()
"""


TARGETS = {
    "inp_ms": ("Lab INP per interactive page", 200, "ms"),
    "lcp_ms": ("Lab LCP per page", 2500, "ms"),
    "cls": ("Lab CLS per page", 0.1, ""),
}


def add_option(parser):
    parser.add_argument(
        "--vitals-js",
        default=None,
        help=f"pinned web-vitals@{VERSION} dist/web-vitals.iife.js, local replay only",
    )


def bundle_at(path):
    if not path.strip():
        raise LookupError("--vitals-js requires a non-empty path")
    try:
        bundle = Path(path).read_bytes()
    except OSError as exc:
        raise LookupError(f"Cannot read --vitals-js: {exc.strerror}") from exc
    if hashlib.sha256(bundle).hexdigest() != DIGEST:
        raise LookupError(
            f"Expected official web-vitals@{VERSION} dist/web-vitals.iife.js"
        )
    return bundle


def prepare(args):
    if args.analyse or args.vitals_js is None:
        return
    try:
        field_samples.require_local(args.app, args.api)
    except LookupError as exc:
        raise LookupError("--vitals-js needs local --app and --api origins") from exc
    bundle = bundle_at(args.vitals_js)
    args.vitals_source = (
        INTRO.replace("ORIGIN", json.dumps(args.app.rstrip("/")))
        + bundle.decode().split("//# sourceMappingURL=")[0]
        + ";\n"
        + CAPTURE
    )


async def install(page, args, measuring):
    if measuring and getattr(args, "vitals_source", None):
        await page.add_init_script(args.vitals_source)


def sanitized(row):
    if (
        not isinstance(row, dict)
        or row.get("eligible") is not True
        or row.get("restored") is not False
        or type(row.get("hides")) is not int
        or row.get("hides") != 1
    ):
        raise ValueError("Incomplete or repeated navigation")
    result = {"version": VERSION}
    for col in ("inp_ms", "lcp_ms", "cls"):
        v = row.get(col)
        if v is None:
            result[col] = None
            continue
        if type(v) not in (int, float) or not 0 <= v < math.inf:
            raise ValueError("Invalid " + col)
        result[col] = v
    if result["lcp_ms"] is not None and row.get("target") in (
        "unknown",
        "other",
        "form",
        "launch",
    ):
        result["target"] = row["target"]
    return result


async def finish(page, origin):
    # A real navigation lets Chrome flush the longest interaction. Intercept
    # the destination inside this context, read the one record and erase it.
    before = await page.evaluate(
        "site => location.origin === site && window.__mvReadVitals?.()", origin
    )
    if not isinstance(before, dict):
        raise ValueError("Missing browser values")
    if before.get("hides") != 0:
        raise ValueError("Earlier hide")
    await page.evaluate("""() => {
     sessionStorage.removeItem('__mv_lab_vitals__');
     window.__mvEnding=true;
 }""")
    end = origin + "/__mv_vitals_result__"
    await page.route(
        end,
        lambda r: r.fulfill(
            status=200,
            body="<!doctype html><title>Done</title>",
            content_type="text/html",
        ),
    )
    await page.goto(end, wait_until="domcontentloaded", timeout=5000)
    raw = await page.evaluate("""()=>{
    const saved=sessionStorage.getItem('__mv_lab_vitals__');
    sessionStorage.removeItem('__mv_lab_vitals__');
    return saved;
 }""")
    if not isinstance(raw, str) or len(raw) > 320:
        raise ValueError("Missing hide data")
    return sanitized(json.loads(raw))


async def collect(run):
    if (
        not run.measuring
        or not run.moments
        or not getattr(run.args, "vitals_source", None)
    ):
        return
    from playwright.async_api import Error as BrowserError

    try:
        run.rec["lab_vitals"] = await finish(run.P.page, run.args.app.rstrip("/"))
    except (BrowserError, ValueError) as error:
        # The rest of the trace is still useful. Leave this page unmeasured.
        run.rec["lab_vitals"] = None
        print(f"[phone-frames] Web Vitals unavailable ({type(error).__name__})")


def pages(runs):
    return [
        {
            "moments": [m.get("name") for m in run["moments"]],
            "interactive": any(m.get("tap") for m in run["moments"]),
            "metrics": run["rec"].get("lab_vitals"),
        }
        for run in runs
    ]


def readings(summary):
    rows = summary.get("lab_vitals_by_page") or []
    count = summary.get("pages")
    if not count or count != len(rows):
        for key in TARGETS:
            yield key, "page coverage", None
        return
    for i, row in enumerate(rows, 1):
        metrics = row.get("metrics") or {}
        for key in TARGETS:
            if (
                key == "inp_ms"
                and row.get("interactive") is False
                and metrics.get(key) is None
            ):
                continue
            value = metrics.get(key) if metrics.get("version") == VERSION else None
            yield key, f"page {i}", value


def describe(rows):
    if not rows:
        return []
    lines = [
        f"- Controlled visits (web-vitals {VERSION}). Real phone p75 remains unmeasured."
    ]
    for i, row in enumerate(rows, 1):
        metrics = row.get("metrics") or {}
        values = []
        for key, (_, _, unit) in TARGETS.items():
            value = metrics.get(key)
            text = f"{value:.5g} {unit}".strip() if value is not None else "unmeasured"
            values.append(f"{key.split('_')[0].upper()} {text}")
        if source := metrics.get("target"):
            values[1] += f" ({source})"
        start = (row.get("moments") or [None])[0]
        name = f" ({start})" if start else ""
        lines.append(f"  - Page {i}{name} — " + ", ".join(values))
    return lines


def complete(result, checks):
    """All requested lab metrics need observed pages, including INP for taps."""
    samples = {key: [] for key in TARGETS}
    for key, _, value in readings(result.get("summary") or {}):
        if type(value) not in (int, float) or not 0 <= value < math.inf:
            return False
        samples[key].append(value)
    # Match each navigation to its own taps. A sample on the join page
    # cannot stand in for a missing gameplay INP.
    rows = result["rows"]
    offset = 0
    for page in result["summary"]["lab_vitals_by_page"]:
        names = page.get("moments")
        if not names or not isinstance(names, list):
            return False
        window = rows[offset : offset + len(names)]
        if names != [row["name"] for row in window]:
            return False
        if page.get("interactive") is not any(row.get("tap") for row in window):
            return False
        offset += len(names)
    if offset != len(rows):
        return False
    for key, values in samples.items():
        entry = checks.get(key) or {}
        if (
            entry.get("eligible") != len(values)
            or entry.get("measured") != len(values)
            or entry.get("worst") != max(values, default=None)
        ):
            return False
    return True
