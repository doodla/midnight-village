"""Chrome's compositor events for a single renderer process.

PipelineReporter can describe the same display several times. Count its end
timestamp once, even when updates from different BeginFrames arrive together.
If any update was partial, the display goes in the partial count. An instant
named DroppedFrame is a separate DevTools observation. It can itself carry a
partial update and cannot be added to presentations to derive a frame rate.

See https://developer.chrome.com/docs/devtools/performance/reference#frames
"""

from bisect import bisect_left
from collections import defaultdict

CATEGORY = "disabled-by-default-devtools.timeline.frame"
EVENTS = {"PipelineReporter", "BeginFrame", "DroppedFrame"}
ALL = "STATE_PRESENTED_ALL"
PARTIAL = "STATE_PRESENTED_PARTIAL"


def _presentations(events):
    """Pair asynchronous reports by process-local id, which Chrome reuses."""
    waiting = {}
    shown = defaultdict(set)
    for event in sorted(events, key=lambda e: e["ts"]):
        key = event.get("id2", {}).get("local")
        if key is None:
            return None
        if event["ph"] == "b":
            if key in waiting:
                return None
            waiting[key] = event.get("args", {}).get("frame_reporter", {}).get("state")
        else:
            state = waiting.pop(key, None)
            if state in (ALL, PARTIAL):
                shown[event["ts"]].add(state)
            elif state not in ("STATE_NO_UPDATE_DESIRED", "STATE_DROPPED"):
                return None
    if waiting or not events:
        return None
    return {
        "presented_all": [at for at, states in shown.items() if states == {ALL}],
        "presented_partial": [at for at, states in shown.items() if PARTIAL in states],
        "mixed": [at for at, states in shown.items() if len(states) > 1],
    }


class Track:
    def __init__(self, events):
        reports, drops = [], []
        layers = set()
        instants = False
        for e in events:
            args = e.get("args", {})
            if e["name"] == "PipelineReporter" and e["ph"] in ("b", "e"):
                reports.append(e)
                layer = args.get("frame_reporter", {}).get("layer_tree_host_id")
            elif (
                e["name"] in ("BeginFrame", "DroppedFrame")
                and e["ph"] in ("I", "i")
                and CATEGORY in e.get("cat", "").split(",")
            ):
                instants = True
                layer = args.get("layerTreeId")
                if e["name"] == "DroppedFrame":
                    drops.append((e["ts"], args.get("hasPartialUpdate")))
            else:
                continue
            if layer is not None:
                layers.add(layer)
        # A clock mark identifies the renderer, not which of two page surfaces
        # in it belongs to the run. Don't sum the work of both.
        self.ambiguous = len(layers) > 1
        self.shown = _presentations(reports)
        self.drops = sorted(at for at, _ in drops) if instants else None
        self.with_update = (
            sorted(at for at, update in drops if update)
            if instants and all(isinstance(update, bool) for _, update in drops)
            else None
        )

    def counts(self, a, b):
        """Count timestamps in [a, b), keeping unrecorded tracks unknown."""
        if self.ambiguous or (self.shown is None and self.drops is None):
            return None

        def count(times):
            if times is None:
                return None
            return bisect_left(times, b) - bisect_left(times, a)

        shown = self.shown or {}
        return {
            "presented_all": count(shown.get("presented_all")),
            "presented_partial": count(shown.get("presented_partial")),
            "mixed": count(shown.get("mixed")),
            "dropped_frame_events": count(self.drops),
            "drops_with_partial_update": count(self.with_update),
        }


def said(counts):
    if counts is None:
        return "Chrome compositor counts unavailable (missing, cut or ambiguous track)"
    shown = "Chrome presentation counts unavailable"
    if counts["presented_all"] is not None:
        shown = (
            f"Chrome compositor recorded {counts['presented_all']} fully presented, "
            f"{counts['presented_partial']} partial (including {counts['mixed']} mixed)"
        )
    drops = "DevTools DroppedFrame count unavailable"
    if counts["dropped_frame_events"] is not None:
        drops = f"DevTools separately recorded {counts['dropped_frame_events']} DroppedFrame events"
        if counts["drops_with_partial_update"] is not None:
            drops += f" ({counts['drops_with_partial_update']} with a partial update)"
    return f"{shown}. {drops}."
