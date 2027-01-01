"""W3C Event Timing for scripted interactions across one measured page.

Install before navigation. Only timings leave the browser, with one duration
per interaction even when events arrive in different batches. Matching a slow
event's start to a measured window establishes timing alone.
https://www.w3.org/TR/event-timing/
"""

import math

OBSERVER = r"""
(() => {
  try {
    if (!PerformanceObserver.supportedEntryTypes.includes('event') ||
        !('interactionId' in PerformanceEventTiming.prototype)) return;
    const longest = new Map();
    const add = entries => {
      for (const e of entries) {
        const {interactionId: id, duration: ms} = e;
        if (!Number.isSafeInteger(id) || id <= 0 || !Number.isFinite(ms) || ms < 16) continue;
        if (longest.get(id)?.duration_ms >= ms) continue;
        const event = {duration_ms: ms};
        if (ms > 200 && Number.isFinite(e.startTime) && e.startTime >= 0) {
          const {startTime: start, processingStart: from, processingEnd: to} = e;
          event.start_ms = start;
          if (Number.isFinite(from) && Number.isFinite(to) && start <= from && from <= to) {
            // The browser rounds duration to 8 ms. Preserve the actual timed
            // intervals and clamp only the inferred presentation delay.
            event.input_wait_ms = from - start;
            event.processing_ms = to - from;
            event.presentation_ms = Math.max(0, ms - (to - start));
          }
        }
        longest.set(id, event);
      }
    };
    const observer = new PerformanceObserver(list => add(list.getEntries()));
    observer.observe({type: 'event', durationThreshold: 16, buffered: true});
    window.__pfEventTiming = () => {
      add(observer.takeRecords());
      observer.disconnect();
      const events = Array.from(longest.values());
      longest.clear();
      const slow = events.filter(e => e.duration_ms > 200);
      // Keep page totals even if setup or a long script fills this detail budget.
      const details = slow.filter(e => e.start_ms !== undefined)
        .sort((a, b) => b.duration_ms - a.duration_ms).slice(0, 64);
      return {observed: events.length,
              slowest_ms: events.reduce((max, e) => Math.max(max, e.duration_ms), 0) || null,
              over_200_ms: slow.length, ...(details.length ? {slow_events: details} : {})};
    };
  } catch (_) {}
})();
"""


def _timing(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0


def by_moment(sample, moments):
    """Attribute only a unique window on this page's clock. Older recordings
    have only the page totals and cannot establish which action ran slowly.
    """
    if not sample or "slow_events" not in sample:
        return sample
    named = []
    events = sample["slow_events"]
    if not isinstance(events, list) or len(events) > sample["over_200_ms"]:
        events = []
    for event in events:
        if not isinstance(event, dict):
            continue
        start, duration = event.get("start_ms"), event.get("duration_ms")
        if not _timing(start) or not _timing(duration) or duration <= 200:
            continue
        matches = [m for m in moments if m["t0"] <= start < m["t1"]]
        if len(matches) != 1:
            continue
        moment = matches[0]
        detail = {
            "moment": moment["name"],
            "offset_ms": round(start - moment["t0"], 1),
            "duration_ms": duration,
        }
        fields = ("input_wait_ms", "processing_ms", "presentation_ms")
        if all(_timing(event.get(k)) for k in fields):
            detail.update({k: round(event[k], 1) for k in fields})
        named.append(detail)
    return {
        **sample,
        "slow_events": named,
        "unassigned_over_200": sample["over_200_ms"] - len(named),
    }


def describe(pages):
    lines = [
        "- Browser Event Timing covers each whole lab page, including setup. "
        "Events below 16 ms are omitted. Durations round to 8 ms. "
        "Field INP requires real visits."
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
            if sample["over_200_ms"]:
                missing = sample.get("unassigned_over_200", sample["over_200_ms"])
                reading += f", {missing} unassigned"
                if missing:
                    reading += " (setup, unknown or omitted)"
        lines.append(f"  - Page {i} — {reading}")
        for event in (sample or {}).get("slow_events", ()):
            detail = (
                f"    - {event['moment']} — {event['duration_ms']:g} ms, "
                f"longest event started +{event['offset_ms']:g} ms"
            )
            if "input_wait_ms" in event:
                detail += (
                    f" (input wait {event['input_wait_ms']:g} ms, "
                    f"processing {event['processing_ms']:g} ms, "
                    f"estimated presentation delay {event['presentation_ms']:g} ms)"
                )
            lines.append(detail)
    return lines
