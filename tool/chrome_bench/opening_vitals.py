"""Lab startup only. Chrome measures eligible HTML, not pixels inside Flutter.

https://web.dev/articles/lcp and https://web.dev/articles/cls
"""

import statistics

# Never copy a node, URL, text or identifier into the recording. A supported
# observer with no candidates gives no LCP. With no shifts it gives zero CLS.
OBSERVER = r"""
(() => {
  let hidden = document.hidden;
  document.addEventListener('visibilitychange', () => { hidden ||= document.hidden; });
  function watch(type, result, add) {
    try {
      if (!PerformanceObserver.supportedEntryTypes.includes(type)) return () => null;
      let lost = false;
      const observer = new PerformanceObserver((list, _, options) => {
        if (options?.droppedEntriesCount) lost = true;
        list.getEntries().forEach(add);
      });
      observer.observe({type, buffered: true});
      return () => {
        observer.takeRecords().forEach(add);
        observer.disconnect();
        return hidden || lost ? null : result;
      };
    } catch { return () => null; }
  }
  const paint = {ms: null, source: null, candidates: 0};
  const lcp = watch('largest-contentful-paint', paint, e => {
    paint.candidates++;
    paint.ms = e.startTime;
    const el = e.element;
    paint.source = !el ? 'unknown' : el.closest('#launch') ? 'launch'
      : el.closest('#mv-name') ? 'form' : 'other';
  });
  const shifts = {score: 0, shifts: 0};
  let first = 0, last = -Infinity, sum = 0;
  const cls = watch('layout-shift', shifts, e => {
    if (e.hadRecentInput) return;
    const at = e.startTime;
    if (at - last >= 1000 || at - first >= 5000) {
      first = at;
      sum = 0;
    }
    last = at;
    sum += e.value;
    shifts.score = Math.max(shifts.score, sum);
    shifts.shifts++;
  });
  window.__pfOpeningVitals = () => ({lcp: lcp(), cls: cls()});
})();
"""
READ = "() => window.__pfOpeningVitals?.() ?? null"


def cell(visits, metric, key):
    """Median, range and coverage. Keep small layout shifts visible."""
    measured = [(visit.get("vitals") or {}).get(metric) for visit in visits]
    values = [v[key] for v in measured if v and v.get(key) is not None]
    coverage = f"{len(values)}/{len(visits)}"
    if not values:
        return f"— ({coverage})"
    if key == "source":
        return ", ".join(sorted(set(values)))
    digits = 4 if metric == "cls" else 0
    summary = f"{statistics.median(values):.{digits}f}"
    limits = f"{min(values):.{digits}f} to {max(values):.{digits}f}"
    return f"{summary} ({limits}, {coverage})"
