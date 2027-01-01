"""An optional controlled local API path, independent of app file throttling."""

import asyncio
import json
import re
import sys
from contextlib import asynccontextmanager

import phone_relay
from app_server import PHONE

MODE = "api-socks-v1"
LIMITS = {
    "latency": 2 * phone_relay.DELAY_NS // 1_000_000,
    "down": phone_relay.DOWN,
    "up": phone_relay.UP,
}
# Send, response and drawing timestamps were rounded independently.
MIN_RTT_MS = LIMITS["latency"] - 1


def ports(args):
    """run.sh chooses two ports for each game. Accept only those origins."""
    if args.analyse:
        raise LookupError("Replay uses only the recorded network profile.")
    targets = []
    for origin in (args.app, args.api):
        match = re.fullmatch(r"http://127\.0\.0\.1:([1-9][0-9]{3,4})", origin)
        if not match or not 1024 <= int(match[1]) <= 65535:
            raise LookupError("--api-link requires local app and API ports.")
        targets.append(match[1])
    if targets[0] == targets[1] or PHONE != LIMITS:
        raise LookupError("--api-link requires separate ports and the phone profile.")
    return targets


@asynccontextmanager
async def launch(args, measuring):
    if not measuring or not getattr(args, "api_link", False):
        yield {}
        return
    # A separate process keeps per-packet scheduling off the Playwright loop.
    child = await asyncio.create_subprocess_exec(
        sys.executable,
        "-I",
        "-B",
        phone_relay.__file__,
        *ports(args),
        stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL,
    )
    # The caller requests both pipes above.
    source, sink = child.stdout, child.stdin
    assert source is not None and sink is not None
    try:
        line = await asyncio.wait_for(source.readline(), 5)
        if not line.strip().isdigit() or not 1 <= int(line) <= 65535:
            raise RuntimeError("Could not start the local API relay.")
        endpoint = f"socks5://{phone_relay.LOCAL}:{int(line)}"
        yield {"proxy": {"server": endpoint}}
    finally:
        sink.close()
        try:
            await asyncio.wait_for(child.wait(), 4)
        finally:
            if child.returncode is None:
                child.kill()
                await child.wait()
    if child.returncode:
        raise RuntimeError("The local API relay stopped prematurely.")
    args.link_counters = checked(json.loads(await source.readline()))


async def shape(cdp, args):
    rates = {
        "latency": PHONE["latency"],
        "downloadThroughput": PHONE["down"],
        "uploadThroughput": PHONE["up"],
    }
    if not getattr(args, "api_link", False):
        await cdp.send("Network.emulateNetworkConditions", {"offline": False, **rates})
        return
    applied = await cdp.send(
        "Network.emulateNetworkConditionsByRule",
        {
            "offline": False,
            "matchedNetworkConditions": [{"urlPattern": args.app + "/*", **rates}],
        },
    )
    if len(applied.get("ruleIds", ())) != 1:
        raise RuntimeError("Static file network rule was not installed.")


def _count(n):
    return type(n) is int and n >= 0


def checked(c):
    """Copy only a fixed set of nonnegative integer counters."""
    keys = {"api", "app", "blocked", "faults"}
    if not isinstance(c, dict) or c.keys() != keys | {"up", "down"}:
        return {}
    if not all(_count(c[k]) for k in keys):
        return {}
    for key in ("up", "down"):
        lane = c[key]
        if not isinstance(lane, dict) or lane.keys() != {"bytes", "min_us"}:
            return {}
        if not all(_count(v) for v in lane.values()):
            return {}
    return c


def _trips(rows):
    for row in rows:
        for action in (row.get("tap") or {}).get("actions") or ():
            # No response is possible on a lost socket. Every actual reply,
            # including a rejection or a raced replay, must pay the RTT.
            sent, reply = action.get("sent_ms"), action.get("reply_ms")
            elapsed = action.get("round_trip_ms")
            status = action.get("status")
            if status is None and reply is None and elapsed is None:
                continue
            # Each timestamp was rounded independently to whole milliseconds.
            if (
                type(status) is not int
                or not 100 <= status <= 599
                or not all(_count(v) for v in (sent, reply, elapsed))
                or abs(reply - sent - elapsed) > 1
            ):
                elapsed = None
            yield action.get("transport"), elapsed


def problem(result):
    if "api_link" not in result and "link_counters" not in result:
        return None
    c = checked(result.get("link_counters"))
    if result.get("api_link") != MODE or result.get("net") != LIMITS or not c:
        return "Missing or invalid controlled-link evidence."
    if not c["api"] or not c["app"] or c["faults"]:
        return "Controlled link bypassed or faulty."
    for lane in ("up", "down"):
        if not c[lane]["bytes"] or c[lane]["min_us"] < phone_relay.DELAY_NS // 1000:
            return "API traffic did not meet the one-way propagation floor."
    for transport, trip in _trips(result.get("rows") or ()):
        if transport not in ("http", "websocket") or not _count(trip):
            return "Missing or invalid action transport, status or reply timing."
        if trip < MIN_RTT_MS:
            return "An API action reply was faster than the controlled link."
    return None


def describe(result):
    if issue := problem(result):
        return issue
    if "api_link" not in result:
        return "No controlled-link proof. WebSocket propagation was not verified."
    counts = result["link_counters"]
    trips = list(_trips(result.get("rows") or ()))
    facts = []
    for key, name in (("http", "HTTP"), ("websocket", "WebSocket")):
        values = [trip for transport, trip in trips if transport == key]
        facts.append(
            f"{name} replies {len(values)}, min {min(values)} ms"
            if values
            else f"{name} replies unobserved"
        )
    return (
        f"Game actions · 75 ms each way · {counts['api']} API connections · "
        + " · ".join(facts)
    )
