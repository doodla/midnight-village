"""First feedback, last substantial visual change and server replies after a tap.
`near` and `anywhere` are page_probe.changes in seconds after pointerdown. Socket
timestamps are monotonic seconds. Each handshake anchors them to the page's wall
clock. Only relative timings, fixed action labels, vote lock flags, transports and
statuses leave the probe. A reply cannot tell when its result was painted.
"""

import json
import math
from dataclasses import dataclass
from urllib.parse import urlsplit

STEP = 0.03  # share that counts as a visible step of a screen filling in
KINDS = {
    "vote": "vote",
    "ready": "ready",
    "action": "action",
    "night-results/seen": "night_results_seen",
}


def _ms(seconds):
    return None if seconds is None else round(seconds * 1000)


@dataclass
class Attempt:
    kind: str
    sent: float
    transport: str = "websocket"
    reply: float | None = None
    status: int | None = None
    lock: bool | None = None

    def timing(self, down):
        return {
            "kind": self.kind,
            **({"lock": self.lock} if self.kind == "vote" else {}),
            "transport": self.transport,
            "sent_ms": _ms(self.sent - down),
            "reply_ms": None if self.reply is None else _ms(self.reply - down),
            "round_trip_ms": None
            if self.reply is None
            else _ms(self.reply - self.sent),
            "status": self.status,
        }


def _seconds(value):
    return type(value) in (int, float) and math.isfinite(value)


def contact_ms(touches):
    """Time between the page's events. A requested hold excludes driver delays."""
    match touches:
        case [("pointerdown", start), ("pointerup", end)] if end >= start:
            return round(end - start)
    return None


def _lock(body):
    lock = body.get("lock") if isinstance(body, dict) else None
    return lock if type(lock) is bool else None


class SocketActions:
    """Match an action id only within its own connection. The two ids live
    solely in the pending lookup. Never retain frame payloads or handshake data.
    """

    def __init__(self, cdp):
        self.sent = []
        self._connections = {}
        cdp.on("Network.webSocketWillSendHandshakeRequest", self._open)
        cdp.on("Network.webSocketClosed", self._close)
        cdp.on("Network.webSocketFrameSent", lambda e: self._frame(e, "action"))
        cdp.on(
            "Network.webSocketFrameReceived", lambda e: self._frame(e, "action_reply")
        )

    def _close(self, event):
        self._connections.pop(event.get("requestId"), None)

    def _open(self, event):
        self._close(event)
        name = event.get("requestId")
        wall, stamp = event.get("wallTime"), event.get("timestamp")
        if name and _seconds(wall) and _seconds(stamp):
            self._connections[name] = wall, stamp, {}

    def _frame(self, event, expected):
        connection = self._connections.get(event.get("requestId"))
        stamp, message = event.get("timestamp"), event.get("response") or {}
        if (
            not connection
            or not _seconds(stamp)
            or not isinstance(message, dict)
            or message.get("opcode") != 1
        ):
            return
        wall, opened, pending = connection
        payload = message.get("payloadData")
        if stamp < opened or not isinstance(payload, str) or expected not in payload:
            return
        try:
            frame = json.loads(payload)
        except (ValueError, RecursionError) as _:
            return
        if (
            not isinstance(frame, dict)
            or frame.get("type") != expected
            or not isinstance(frame.get("body"), dict)
        ):
            return
        key = frame.get("id")
        if type(key) is not int or not 0 < key < 2**53:
            return
        at = wall + (stamp - opened)
        if expected == "action":
            kind = frame.get("kind")
            if not isinstance(kind, str) or kind not in KINDS:
                return
            lock = _lock(frame["body"]) if kind == "vote" else None
            attempt = Attempt(KINDS[kind], at, lock=lock)
            self.sent.append(attempt)
            # Two outstanding sends with the same id cannot be disambiguated.
            pending[key] = None if key in pending else attempt
        else:
            attempt, status = pending.get(key), frame.get("status")
            if (
                not attempt
                or at < attempt.sent
                or type(status) is not int
                or not 100 <= status <= 599
            ):
                return
            del pending[key]
            attempt.reply, attempt.status = at, status


def _http_kind(call):
    if call[1] == "POST":
        path = urlsplit(call[0]).path.partition("/api/onuw/games/")[2]
        game, _, kind = path.partition("/")
        if game:
            return KINDS.get(kind.rstrip("/"))
    return None


def http_lock(req):
    """A pick and a lock post to the same URL. Keep only the distinction."""
    if _http_kind((req.url, req.method)) == "vote":
        try:
            return _lock(json.loads(req.post_data_buffer))
        except (TypeError, ValueError, RecursionError) as _:
            pass
    return None


def _actions(P, down, calls):
    socket = getattr(P, "socket_actions", None)
    attempts = [a for a in socket.sent if a.sent >= down] if socket else []
    kinds = {a.kind for a in attempts}
    for call in calls:
        kind = _http_kind(call)
        if kind and (not kinds or kind in kinds):
            status = call[4] if len(call) > 4 else None
            lock = call[5] if len(call) > 5 else None
            attempts.append(Attempt(kind, call[2], "http", call[3], status, lock))
    return sorted(attempts, key=lambda a: a.sent)


def _http_label(call, down):
    path = _http_kind(call) or urlsplit(call[0]).path.split("/api", 1)[-1]
    duration = "?" if call[3] is None else _ms(call[3] - call[2])
    return f"{call[1]} {path} {_ms(call[2] - down)}+{duration} ms"


def tapped(P, box, hold, down_s, near, anywhere):
    calls = [r for r in P.requests if r[2] >= down_s - 0.005 and "/api/" in r[0]]
    actions = _actions(P, down_s, calls)
    # Reads, preflights and unrelated writes may finish before the command.
    replies = [a.reply for a in actions] if actions else [r[3] for r in calls]
    answered = min((at for at in replies if at is not None), default=None)
    success = min(
        (
            a.reply
            for a in actions
            if a.reply is not None and a.status and 200 <= a.status < 300
        ),
        default=None,
    )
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
        "action_2xx_ms": None if success is None else _ms(success - down_s),
        "actions": [a.timing(down_s) for a in actions],
        "requests": [_http_label(r, down_s) for r in calls[:5]],
        # The screen's steps: (ms after the finger, share of the screen changed).
        "steps": [(_ms(t), s) for t, s in anywhere if s > STEP][:12],
    }
    if answered is None:
        tap["before_server"] = "no reply" if actions or calls else "no request"
    elif first is not None:
        tap["before_server"] = first < answered - down_s
    return tap
