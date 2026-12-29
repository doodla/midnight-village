"""W3C Event Timing for scripted interactions across one measured page.

Install before navigation. Only aggregate numbers leave the browser, with
one duration per interaction even when events arrive in different batches.
https://www.w3.org/TR/event-timing/
"""

OBSERVER = r"""
(() => {
  try {
    if (!PerformanceObserver.supportedEntryTypes.includes('event') ||
        !('interactionId' in PerformanceEventTiming.prototype)) return;
    const longest = new Map();
    const add = entries => {
      for (const {interactionId: id, duration: ms} of entries) {
        if (id > 0 && Number.isFinite(ms) && ms >= 16)
          longest.set(id, Math.max(longest.get(id) || 0, ms));
      }
    };
    const observer = new PerformanceObserver(list => add(list.getEntries()));
    observer.observe({type: 'event', durationThreshold: 16, buffered: true});
    window.__pfEventTiming = () => {
      add(observer.takeRecords());
      observer.disconnect();
      const times = Array.from(longest.values());
      longest.clear();
      return {observed: times.length, slowest_ms: times.length ? Math.max(...times) : null,
              over_200_ms: times.filter(ms => ms > 200).length};
    };
  } catch (_) {}
})();
"""


def describe(pages):
    lines = [
        "- Browser Event Timing covers each whole lab page, including setup. "
        "Events below 16 ms are omitted. Field INP requires real visits."
    ]
    for i, sample in enumerate(pages, 1):
        if sample is None:
            reading = "unavailable"
        elif sample["observed"] == 0:
            reading = "no qualifying interactions observed"
        else:
            reading = (
                f"{sample['observed']} observed, slowest {sample['slowest_ms']:g} ms, "
                f"{sample['over_200_ms']} over 200 ms"
            )
        lines.append(f"  - Page {i} — {reading}")
    return lines
