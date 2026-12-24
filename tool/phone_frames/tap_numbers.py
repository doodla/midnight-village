"""A tap's numbers: when the screen first answered the finger, when it was done, and what
the server had said by then. `near` and `anywhere`: page_probe.changes beside the control
and on the whole screen, in seconds after the finger."""

STEP = 0.03  # share that counts as a visible step of a screen filling in


def _ms(seconds):
    return None if seconds is None else round(seconds * 1000)


def tapped(P, box, hold, down_s, near, anywhere):
    calls = [r for r in P.requests if r[2] >= down_s - 0.005 and "/api/" in r[0]]
    answered = min((r[3] for r in calls), default=None)
    first = near[0][0] if near else None
    big = [t for t, s in anywhere if s > STEP] + [t for t, s in near if s > 0.05]
    last = max(big, default=None)
    tap = {
        "control": box["label"][:40],
        "held_ms": round(hold * 1000),
        "first_ms": _ms(first),
        "first_anywhere_ms": _ms(anywhere[0][0] if anywhere else None),
        "final_ms": _ms(last),
        "server_ms": None if answered is None else _ms(answered - down_s),
        "requests": [
            f"{r[1]} {r[0].split('/api', 1)[-1]} {_ms(r[2] - down_s)}+{_ms(r[3] - r[2])} ms"
            for r in calls
        ][:5],
        # The screen's steps: (ms after the finger, share of the screen changed).
        "steps": [(_ms(t), s) for t, s in anywhere if s > STEP][:12],
    }
    if answered is None:
        tap["before_server"] = "no request"
    elif first is not None:
        tap["before_server"] = first < answered - down_s
    return tap
