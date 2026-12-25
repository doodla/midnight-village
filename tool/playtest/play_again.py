"""Play again from What happened: tapped once the host has gone on, in the same moment as
the host, and the story opened just after.
"""

import asyncio
import random
import re
import time

from evenings import EVENINGS, FIVE, g, small
from glass import Film, guard_lines, lobby_foot
from holds import BUSY
from own_taps import ACTS, back, gone, table_of
from seats import Fault


async def still_watching(t):
    """The host plays again while two guests watch What happened, one marked to go again
    and one not. What are they offered, and does each tap on it do something?"""
    host, (marked, plain) = t.host, t.phones[-2:]
    await marked.tap("^Play again")
    for p in (marked, plain):
        await p.tap("^What happened")
    await asyncio.sleep(1.5)
    await host.tap("^Play again")
    await asyncio.sleep(2)
    for p in (marked, plain):
        await p.shot("host went on")
        for i in range(1, 4):
            before, since = await p.text(), time.time()
            box = await p.says("^Play again|^Go again")
            if not box or box["off"]:
                t.verdicts.append(
                    f"{p.name}, tap {i}: no live Play again; {before[:6]}"
                )
                break
            await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
            await asyncio.sleep(2)
            answers = [
                (k, words[:80])
                for at, k, words in p.heard
                if at > since and re.match("POST .*/again/", k)
            ]
            same = await p.text() == before
            t.verdicts.append(
                f"{p.name}, tap {i} on Play again: {answers}, "
                f"{'nothing changes' if same else 'the screen changes'}"
            )
            if any(" 409" in k for k, _ in answers):
                t.fault(f"{p.name}: Play again was offered and refused, {answers}")
        await p.shot("after the taps")
        t.note(f"{p.name} sees {await p.text()}")
    for p in (marked, plain):
        way = await p.says("^The result|^Go on")
        if way:
            await p.touch(way["x"] + way["w"] / 2, way["y"] + way["h"] / 2)
    await asyncio.sleep(3)
    for p in (marked, plain):
        await p.shot("at the end")
        t.note(f"{p.name} at the end sees {(await p.text())[:8]}")


async def late_story(t):
    """The host plays again, and each guest taps What happened a moment later: does it
    open, or has the end board gone from under the finger?"""
    guests, after = t.phones[1:], (0.0, 0.4, 1.0, 2.0)
    spot = {p.name: await p.wait("^What happened", 60) for p in guests}
    await t.host.tap("^Play again")
    went = time.time()

    async def one(p, wait):
        await asyncio.sleep(max(0, went + wait - time.time()))
        there, box = await p.says("^What happened"), spot[p.name]
        at = time.time() - went
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        await asyncio.sleep(0.3)
        soon = (await p.text())[:4]
        await asyncio.sleep(3)
        await p.shot("after the tap")
        t.verdicts.append(
            f"{p.name} taps What happened {at:.2f} s after Play again (still there: "
            f"{bool(there)}): 0.3 s later {soon}, then {(await p.text())[:6]}"
        )

    await asyncio.gather(*(one(p, after[i % 4]) for i, p in enumerate(guests)))


async def again_together(t):
    """Guests in What happened tap Play again just before or after the host does: does
    each come to the table by that tap, or by the next one at the latest?"""
    guests = t.phones[1:]
    for p in guests:
        await p.tap("^What happened")
    spot = {p.name: await p.wait("^Play again", 20) for p in t.phones}
    went = time.time() + 3
    after = random.sample(
        (-2.0, -0.5, -0.3, -0.1, 0.0, 0.1, 0.2, 0.3, 0.5), len(guests)
    )

    async def tap(p, wait):
        box = spot[p.name]
        await asyncio.sleep(max(0, went + wait - time.time()))
        at = time.time() - went
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
        return at

    async def one(p, wait):
        at, way = await tap(p, wait), "by that tap"
        await asyncio.sleep(max(0, went + 5 - time.time()))
        if not await p.says("^Scan to join"):
            await p.shot("not at the table")
            way = f"not by that tap, sees {(await p.text())[:5]}"
            await tap(p, 0)
            await asyncio.sleep(4)
            if not await p.says("^Scan to join"):
                way += f"; nor by the next: {(await p.text())[:5]}"
                t.fault(f"{p.name}, tap {at:+.2f} s: {way}")
        await p.shot("in the end")
        sent = [
            f"{k.split('/lobbies/')[-1]} at {when - went:+.2f}"
            for when, k, words in p.heard
            if when > went - 1
            and ("/again/" in k or "game_reset" in words or "lobby" in words[:30])
        ]
        t.verdicts.append(f"{p.name} taps {at:+.2f} s from the host: {way}; {sent[:5]}")

    await asyncio.gather(tap(t.host, 0), *map(one, guests, after, strict=True))


async def follow(p, went, most):
    """What `p`'s phone shows until `most` s after `went`, as [seconds, screen]."""
    seen = []
    while time.time() < went + most:
        words = await p.text()
        where = "the table" if "Scan to join" in words else " / ".join(words[:2])
        where = re.sub(r"[0-9]+:[0-9]+|[0-9]+ s$", "clock", where)
        if not seen or seen[-1][1] != where:
            seen.append((round(time.time() - went, 1), where))
        await asyncio.sleep(0.2)
    return seen


async def goes_along(t):
    """The host goes on with six at the end: those who said Play again in What happened
    come along by themselves, one who said nothing stays there and may come later, and
    so does one who said it on the board and opened the story after it."""
    *inside, board, opened, silent = t.phones[1:]
    await board.tap("^Play again")
    await opened.tap("^Play again")
    for p in (*inside, opened, silent):
        await p.tap("^What happened")
    for p in inside:
        await p.tap("^Play again")
    await asyncio.sleep(3)
    await t.host.tap("^Play again")
    went = time.time()
    guests = t.phones[1:]
    ways = await asyncio.gather(*(follow(p, went, 15) for p in guests))
    for p, seen in zip(guests, ways, strict=True):
        said = {board.name: "said it on the board", silent.name: "said nothing"}
        said |= {opened.name: "said it, then opened the story"}
        there = seen[-1][1] == "the table"
        t.verdicts.append(f"{p.name}, {said.get(p.name, 'said it inside')}: {seen}")
        if (p in inside or p is board) and not there:
            t.fault(f"{p.name} said Play again and was not taken along: {seen}")
        if p in (opened, silent) and any(w == "the table" for _, w in seen):
            t.fault(f"{p.name} was taken to the table unasked: {seen}")
        await p.shot("15 s on")
        if not there:
            await p.tap("^Play again|^Go again")
            await asyncio.sleep(4)
            if not await p.says("^Scan to join"):
                t.fault(f"{p.name}: one tap later does not lead to the table")


async def mind_changed(t, line_first, deal):
    """In What happened two guests say Play again, then on a dead line one taps Leave and
    one takes it back; the host goes on. Neither may be taken to the table: the first
    ends at the door, the second stays, and one more tap leads them there. With `deal`
    the host starts at once: the server still counts both, so both belong in the game.
    `line_first`: their lines are back just before the host's tap, or 3 s after it (with
    `deal`: 3 s after the start)."""
    leaver, stayer = t.phones[-2:]
    for p in t.phones[1:-2]:
        await p.tap("^Play again")
    for p in (leaver, stayer):
        await p.tap("^What happened")
        await p.tap("^Play again")
    await asyncio.sleep(3)
    for p in t.phones[1:]:
        if not any(re.match("POST .*/again/ 200", k) for _, k, _ in p.heard):
            raise Fault(f"BENCH: {p.name}'s Play again did not arrive")
    await asyncio.gather(gone(leaver), gone(stayer))
    await leaver.tap("^Leave$")
    button = await stayer.wait("^Play again|^Go again", 10)
    await stayer.touch(button["x"] + button["w"] / 2, button["y"] + button["h"] / 2)
    await asyncio.sleep(2)
    for p in (leaver, stayer):
        await p.shot("on the dead line")
        t.verdicts.append(f"{p.name}, line dead: {(await p.text())[-5:]}")
    if line_first:
        await asyncio.gather(back(leaver), back(stayer))
    await t.host.tap("^Play again")
    went = time.time()
    watching = [asyncio.ensure_future(follow(p, went, 45)) for p in (leaver, stayer)]
    if deal:
        await t.host.tap("^Start")
        t.verdicts.append(f"the start: {time.time() - went:.1f} s after Play again")
    if not line_first:
        await asyncio.sleep(3)
        await asyncio.gather(back(leaver), back(stayer))
        t.verdicts.append(
            f"the lines: back {time.time() - went:.1f} s after Play again"
        )
    ways = await asyncio.gather(*watching)
    for p, seen in zip((leaver, stayer), ways, strict=True):
        await p.shot("45 s on")
        t.verdicts.append(f"{p.name}, from the host's tap: {seen}")
        if not deal and any(where == "the table" for _, where in seen):
            t.fault(f"{p.name} was taken to the table: {seen}")
    sees = await t.host.text()
    await t.host.shot("45 s on")
    t.verdicts.append(f"{t.host.name} sees {sees}")
    if deal:
        return
    if leaver.name in sees:
        t.fault(f"{leaver.name} is still on the host's list after a lost Leave")
    if await stayer.says("^Play again|^Go again"):
        await stayer.tap("^Play again|^Go again")
        await asyncio.sleep(4)
    if not await stayer.says("^Scan to join"):
        t.fault(f"{stayer.name}: one more tap does not lead to the table")
    await stayer.shot("after one more tap")


async def second_thoughts(t):
    """Guests say Play again and press once more, thinking they must: at once, after 7 s,
    after 7 s and then again as the button says so. What does every phone show, and who
    is at the table when the host goes on?"""
    once, twice, late, back_in = t.phones[1:5]
    spot = {p.name: await p.wait("^Play again", 60) for p in t.phones[1:5]}

    async def press(p):
        box = spot[p.name]
        await p.touch(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)

    async def says(p):
        words = await p.text()
        return [w for w in words if re.search("^Play again|^Go again|You're in", w)]

    async def double(p):
        """Two taps at several paces, in a second tab that never speaks: to the table's own
        tabs, which do, a tap is a screen reader's, and those are never held back. Each
        touch goes at its time, not waiting for the one before (that took up to 0.8 s);
        sent in one go the app took both as one press, even 0.5 s apart."""
        page = await p.ctx.new_page()
        said = []
        page.on(
            "request",
            lambda r: (
                "/again/" in r.url
                and r.method == "POST"
                and said.append("true" in (r.post_data or ""))
            ),
        )
        await page.add_init_script(
            "window.downs = []; addEventListener('pointerdown', "
            "(e) => window.downs.push(e.timeStamp), true)"
        )
        await page.goto(p.app, wait_until="commit")
        await asyncio.sleep(15)
        touch, box = (await p.ctx.new_cdp_session(page)).send, spot[p.name]
        point = {"x": box["x"] + box["w"] / 2, "y": box["y"] + box["h"] / 2}

        async def fingers(*downs):
            began = time.time()
            steps = [
                (at + more, kind)
                for at in downs
                for more, kind in ((0, "Start"), (0.05, "End"))
            ]

            async def step(after, kind):
                await asyncio.sleep(max(0, began + after - time.time()))
                points = [point] if kind == "Start" else []
                event = {"type": f"touch{kind}", "touchPoints": points}
                await touch(
                    "Input.dispatchTouchEvent", event | {"timestamp": began + after}
                )

            await asyncio.gather(*(step(*one) for one in steps))
            await asyncio.sleep(2)

        for gap in (0.1, 0.16, 0.22, 0.27, 0.5, 0.7):
            said.clear()
            await page.evaluate("() => { window.downs = []; }")
            await fingers(0, gap)
            downs = await page.evaluate("() => window.downs")
            t.verdicts.append(
                f"{p.name}'s fingers land {[round(d - downs[0]) for d in downs]} ms, "
                f"sent {said}"
            )
            await page.screenshot(path=f"{p.folder}/{p.name}-double-{gap}.png")
            if said != ([True] if gap < 0.3 else [True, False]):
                t.fault(f"{p.name}: two taps {gap} s apart sent {said}")
            if said and said[-1]:
                await fingers(0)  # taken back: the next pair starts afresh
        await fingers(0)  # and marked in the end
        await page.close()

    async def one(p, waits):
        for i, wait in enumerate(waits):
            await asyncio.sleep(wait)
            await (double(p) if p is twice else press(p))
            await asyncio.sleep(1.5)
            await p.shot(f"after press {i + 1}")
            t.verdicts.append(f"{p.name}, after press {i + 1}: {await says(p)}")

    await asyncio.gather(
        one(once, [0]),
        one(twice, [0]),
        one(late, [0, 5.5]),
        one(back_in, [0, 5.5, 3]),
    )
    await t.host.shot("the marks")
    marks = [w for w in await t.host.text() if "again" in w.lower() or "in" == w[-2:]]
    t.verdicts.append(f"the host sees {marks}")
    await t.host.tap("^Play again")
    await asyncio.sleep(4)
    for p in t.phones:
        await p.shot("the host went on")
        words = await p.text()
        listed = [
            q.shown for q in t.phones if any(w.startswith(q.shown) for w in words)
        ]
        t.verdicts.append(f"{p.name}: {words[0]!r}, lists {listed}")
        if "Scan to join" not in words or len(listed) < len(t.phones):
            t.fault(f"{p.name} is not at a full table: {words[:12]}")


ACTS |= {
    "second_thoughts": second_thoughts,
    "again_together": again_together,
    "goes_along": goes_along,
    "late_story": late_story,
    "mind_changed": mind_changed,
    "still_watching": still_watching,
}
EVENINGS["still_watching"] = {
    "players": FIVE,
    "games": [g(*small(FIVE, "Bea", "Cal"))],
    "tables": ("still_watching",),
}
EVENINGS["again_together"] = EVENINGS["still_watching"] | {
    "tables": ("again_together",)
}
EVENINGS["second_thoughts"] = EVENINGS["still_watching"] | {
    "tables": ("second_thoughts",)
}
EVENINGS["late_story"] = EVENINGS["still_watching"] | {"tables": ("late_story",)}
SIX = [*FIVE, "Fay"]
ROLES, _, *REST = small(SIX, "Bea", "Cal")
CENTRE = ["Werewolf", "Troublemaker", "Drunk"]  # a deck has three Villagers at most
AT_SIX = {"players": SIX, "games": [g(ROLES, CENTRE, *REST)]}
EVENINGS["goes_along"] = AT_SIX | {"tables": ("goes_along",)}
for deal in (False, True):
    for word, line_first in (("line_first", True), ("news_first", False)):
        EVENINGS[f"mind_changed_{word}{'_deal' * deal}"] = AT_SIX | {
            "tables": ("mind_changed", line_first, deal)
        }


TICKS = """
window.__ticks = [];
(function tick() {
  __ticks.push((performance.timeOrigin + performance.now()) / 1000);
  requestAnimationFrame(tick);
})();
"""


async def host_twice(t, answer, then):
    """The host presses Play again on the end board, the server answers `answer` s late,
    and the finger presses the same spot `then` s after the lobby is on the glass. Up to
    half a second it was the old button that was meant: no game starts. From 0.6 s on it is
    a wanted Start. Where none was wanted, a press 5 s later must start the game."""
    host = t.host
    box = await host.wait("^Play again", 30, on=True)
    page, heard, starts, news = await host.ctx.new_page(), [], [], []

    async def slowly(route):
        got = await route.fetch()
        await asyncio.sleep(answer)
        await route.fulfill(response=got)

    def answered(r):
        if r.url.endswith("/play-again/") and r.request.method == "POST":
            heard.append(time.time())
        if re.search("/(start|games)/$", r.url) and r.request.method == "POST":
            starts.append((time.time(), r.url.split("/api")[-1], r.status))

    def frame(f):  # the lobby by the open line, which no answer holds up
        if '"waiting"' in str(f):
            news.append(time.time())

    page.on("websocket", lambda ws: ws.on("framereceived", frame))
    page.on("response", answered)
    said = guard_lines(page)
    if answer:
        await page.route("**/play-again/", slowly)
    await page.add_init_script(BUSY + TICKS)
    await page.goto(host.app, wait_until="commit")
    for p in t.phones:  # one page a phone: this machine is small
        await p.page.goto("about:blank")
    await asyncio.sleep(12)
    film = Film(page, lobby_foot, f"{host.folder}/film")
    await film.roll()
    await asyncio.sleep(2)
    send = (await host.ctx.new_cdp_session(page)).send
    x, y = box["x"] + box["w"] / 2, box["y"] + box["h"] / 2

    async def press():
        at = [{"x": x, "y": y, "radiusX": 6, "radiusY": 6, "force": 1}]
        for kind, points in (("touchStart", at), ("touchEnd", [])):
            event = {"type": kind, "touchPoints": points}
            await send("Input.dispatchTouchEvent", event)
            await asyncio.sleep(0.05 if points else 0)
        return (await page.evaluate("__landed"))[-1]

    async def dealt():
        return (await table_of(t, host))["status"] == "in_game"

    file = f"{host.folder}/{host.name}-g{host.round}-again"
    await page.screenshot(path=f"{file}-0.png")
    film.mark()
    news.clear()
    first = await press()
    lobby = await film.shown()
    await asyncio.sleep(max(0, lobby + then - time.time()))
    second = await press() - lobby
    await page.screenshot(path=f"{file}-1-after-second.png")
    await asyncio.sleep(5)
    await page.screenshot(path=f"{file}-2-later.png")
    began, later = await dealt(), None
    if not began:
        await press()
        await asyncio.sleep(5)
        later = await dealt()
        await page.screenshot(path=f"{file}-3-control.png")
    ticks = [tick - first for tick in await page.evaluate("__ticks")]
    ticks = [round(tick, 2) for tick in ticks if 0 < tick < lobby - first + 0.3]
    after = {
        "the app's frames": ticks,
        "the lobby's news on the open line": [round(n - first, 2) for n in news[:2]],
        "the answer": [round(n - first, 2) for n in heard],
        "the lobby on the glass": round(lobby - first, 2),
        "the second press": round(lobby + second - first, 2),
        "Start sent": [(round(n - first, 2), status) for n, _, status in starts],
        "the film's zero": round(film.zero - first, 2),
    }
    t.verdicts.append(
        f"seconds after the first press: {after}; the second press {second:+.2f} s from "
        f"the lobby's first picture: a game began {began}; 5 s later: {later}; {said}"
    )
    if second < 0.5 and began:
        t.fault(f"a second press {second:+.2f} s after the lobby showed began a game")
    if second >= 0.6 and not began:
        t.fault(f"a wanted Start {second:+.2f} s after the lobby showed did nothing")
    if later is False:
        t.fault("BENCH? a press 5 s later began no game either")


ACTS["host_twice"] = host_twice
TWICE = [(0.35, 0.02), (0.35, 0.2), (0.45, 0.02), (0.45, 0.2), (0.7, 0.1), (1.5, 0.1)]
TWICE += [(0.45, 0.65), (0, 0.65)]
for i, (answer, then) in enumerate(TWICE):
    EVENINGS[f"host_twice_{i}"] = {
        "players": FIVE[:4],
        "games": [g(*small(FIVE[:4], "Bea", "Cal"))],
        "tables": ("host_twice", answer, then),
    }
