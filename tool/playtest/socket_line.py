"""Choices lost, held or never answered on the game socket, each told in the log as it
happens: a case whose drop never happened is no case ("NOT TESTED").

A phone's socket passes through here message by message; its line goes as in line.py.
"""

import asyncio
import json
import re
import sys
import time

from evenings import EVENINGS
from seats import still

# How a choice is lost. `cut` ones take the line away too.
#   unheard: the message never leaves the phone, and the line goes
#   unanswered: the server has it and has answered; the answer is lost, and the line goes
#   silent_*: the same, and the browser is not told
#   no_reply: the socket lives, the server hears, no answer to a choice ever comes
#   dumb: this socket carries nothing more either way; HTTP works
#   late: the message is out for `s` seconds; what comes after it passes it
#   late_reply: its answer is out for `s` seconds
#   kept: sent into a line that is gone, whose connections go on when it is back
CUTS = ("unheard", "unanswered", "silent_unheard", "silent_unanswered")
KEPT = ("kept", "silent_kept")


class Sock:
    """What becomes of one phone's choices on its game socket."""

    def __init__(self, p):
        self.p, self.done = p, []
        self.rule: dict | None = None
        self.eat, self.late = set(), {}
        self.sent = []  # (when, road, kind, body)
        self.offered = set()  # the sockets' addresses whose server takes choices

    def say(self, words):
        self.done.append((time.time(), words))
        self.p.heard.append((time.time(), "bench", words))

    def set(self, mode, kind, s=5.0, lock=None):
        self.done, self.sent = [], []
        self.eat, self.late = set(), {}  # a new game counts its messages from 1
        self.rule = {"mode": mode, "kind": kind, "s": s, "lock": lock}

    def cut(self, silent, s, kept=False):
        self.p.line.lose(kept)  # at once; the browser is told a moment later
        self.task = asyncio.ensure_future(self.p.cut((s,), told=not silent, kept=kept))

    def asked(self, r):
        """An HTTP copy of a choice."""
        if r.method == "POST" and (
            m := re.search(
                r"/onuw/games/[^/]+/(vote|ready|action|night-results/seen)/", r.url
            )
        ):
            self.sent.append((time.time(), "http", m[1], r.post_data))

    def meet(self, ws):
        server, dead = ws.connect_to_server(), []
        loop = asyncio.get_running_loop()

        def up(m):
            try:
                f = json.loads(m)
            except ValueError:
                f = {}
            if dead:
                return
            if f.get("type") != "action":
                return server.send(m)
            kind, body, n = f["kind"], f["body"], f["id"]
            self.sent.append((time.time(), "socket", kind, json.dumps(body)))
            r = self.rule
            if (
                not r
                or kind != r["kind"]
                or (r["lock"] is not None and bool(body.get("lock")) != r["lock"])
            ):
                return server.send(m)
            mode, s = r["mode"], r["s"]
            if mode == "no_reply":
                self.eat.add(n)
                return server.send(m)
            self.rule = None  # the others are for one message
            if mode.endswith("kept"):
                self.say(f"{kind} #{n} sent INTO A GONE LINE, {s} s, kept")
                self.cut("silent" in mode, s, True)
                server.send(m)
            elif mode.endswith("unheard"):
                self.say(f"{kind} #{n} DROPPED before it left, line gone {s} s")
                self.cut("silent" in mode, s)
            elif mode.endswith("unanswered"):
                self.eat.add(n)
                self.late[n] = ("silent" in mode, s)
                server.send(m)
            elif mode == "dumb":
                dead.append(1)
                self.say(f"{kind} #{n} DROPPED, this socket is dumb from now on")
            elif mode == "late":
                self.say(f"{kind} #{n} HELD on its way for {s} s")

                def go():
                    self.say(f"{kind} #{n} reaches the server now")
                    server.send(m)

                loop.call_later(s, go)
            elif mode == "late_reply":
                self.late[n] = s
                server.send(m)

        def down(m):
            if dead:
                return
            if '"actions"' in m[:30]:
                self.offered.add(ws.url)
            if '"action_reply"' in m[:40]:
                f = json.loads(m)
                n = f["id"]
                if n in self.eat:
                    self.say(f"answer {f['status']} to #{n} LOST")
                    if n in self.late:
                        self.cut(*self.late.pop(n))
                    return
                if n in self.late:
                    s = self.late.pop(n)
                    self.say(f"answer {f['status']} to #{n} HELD for {s} s")
                    loop.call_later(s, lambda: ws.send(m))
                    return
                self.p.heard.append((time.time(), "answer", m[:200]))
            ws.send(m)

        ws.on_message(up)
        server.on_message(down)


async def install(p):
    p.sock = Sock(p)
    p.page.on("request", p.sock.asked)
    await p.page.route_web_socket(re.compile("/ws/game/"), p.sock.meet)


CLAIM = {  # words that say the server has it, per stage
    "ready": r"^Ready.*Pressed",
    "ready to vote": r"^Ready to vote.*Pressed",
    "night": r"^Chosen",
    "vote": r"\bYour vote\b",
}


def has(me, stage, want=None):
    """What the server holds for this phone at this stage, in a word."""
    if stage == "ready":
        open_ = me["phase"] == "night" and not me["current_wave"]
        return bool(me["ready"]) if open_ else True
    if stage == "ready to vote":
        return bool(me["ready"]) if me["phase"] == "discussion" else True
    if stage == "night":
        return me["phase"] != "night" or not (me["action_prompt"] or {}).get(
            "chooses_left"
        )
    if me["phase"] != "voting":
        return True  # the last one's own: the count is checked at the end
    v = me["my_vote"] or {}
    return bool(v.get("locked")) and v.get("target_player_id") == want


async def follow(t, p, stage, mode, want=None, most=45):
    """From the tap on: every change of the screen beside what the server holds, until
    both have been at rest; one verdict."""
    began, shown, landed, rows, shots = time.time(), None, None, [], 0
    quiet, false_, again = time.time(), [], []
    while time.time() - began < most:
        me = await t.me(p)
        words = list(still(await p.text()))
        now = time.time() - began
        got = has(me, stage, want)
        vote = me.get("my_vote") if stage == "vote" else None
        if got and landed is None:
            landed = now
            quiet = time.time()
            rows.append(f"{now:5.1f} s  SERVER HAS IT {vote or ''}")
        if any(re.search(CLAIM[stage], w) for w in words) and not got:
            if not has(await t.me(p), stage, want):
                false_.append(f"{now:.1f} s")
        if got and began + now > p.back_at and any("Try again" in w for w in words):
            again.append(now)
        if words != shown:
            new = [w for w in words if w not in (shown or [])][:7]
            rows.append(
                f"{now:5.1f} s  server {'has' if got else 'not'} {vote or ''} | {new}"
            )
            shown, quiet = words, time.time()
            if shots < 6:
                shots += 1
                await p.page.screenshot(
                    path=f"{p.folder}/{p.name}-g{p.round}-sock-{stage.replace(' ', '-')}-{shots}.png"
                )
        back = p.back is None or p.back.done()
        if (
            landed is not None
            and back
            and time.time() - quiet > 5
            and time.time() - p.back_at > 6
        ):
            break
        await asyncio.sleep(0.15)
    s = p.sock
    s.rule = None
    roads = [
        f"{'+' if at > began else ''}{at - began:.2f} {road}"
        + (
            ""
            if stage != "vote"
            else " lock"
            if '"lock": true' in (b or "") or '"lock":true' in (b or "")
            else " pick"
        )
        for at, road, _, b in s.sent
    ]
    proof = [f"{at - began:+.2f} {w}" for at, w in s.done]
    how = (
        f"landed {landed:.1f} s"
        + (
            f", {began + landed - p.back_at:+.1f} s from the line's return"
            if mode in CUTS + KEPT
            else ""
        )
        if landed is not None
        else "LOST"
    )
    head = f"{p.name} g{p.round} {stage} [{mode}]: {how}"
    if mode != "plain" and not s.done:
        head += " NOT TESTED"
    if false_:
        head += f" FALSE: said done at {false_}"
    if again:
        head += f" OFFERED 'Try again' at {again[0]:.1f}-{again[-1]:.1f} s, line up and already in"
    t.verdicts.append(f"{head}; sent {roads}; proof {proof}")
    print(f"  CASE {head}\n     proof {proof}\n     sent {roads}", flush=True)
    for r in rows:
        print("     " + r, flush=True)
    if landed is None or false_:
        t.fault(head)


async def stages(t, g):
    play = sys.modules["__main__"]
    ada, others = t.phones[0], t.phones[1:]

    def mode(p, stage):
        return g["sock"].get((p.name, stage), ("plain", 0))

    async def act(p, stage, kind, tap, **more):
        m, s = mode(p, stage)
        for _ in range(200):  # until this game's socket takes choices
            if any(t.game in a for a in p.sock.offered):
                break
            await asyncio.sleep(0.1)
        if m != "plain":
            p.sock.set(m, kind, s, more.get("lock"))
        else:
            p.sock.done, p.sock.sent = [], []
        await tap()
        await follow(t, p, stage, m, more.get("want"))

    async def first(one):
        """The four with their lines, then Ada, who keeps the stage open for them."""
        await t.every(one, others)
        await one(ada)

    async def look(p):
        await p.wait("Your card, hidden", 60)
        await p.tap("Your card, hidden")
        await p.wait(play.READY, 20, on=True)
        await act(p, "ready", "ready", lambda: p.tap(play.READY))

    await first(look)
    await t.phase("night")

    async def night(p):
        while (await t.me(p))["current_wave"] < 2:
            await asyncio.sleep(0.2)
        await asyncio.sleep(1.5)
        words = play.picks(g["acts"].get(p.name))
        for w in words:
            for _ in range(3):
                if await p.pick(w):
                    break
        button = f"\\w[\\w ]* {', '.join(words)}"
        await act(p, "night", "action", lambda: p.tap(f"^({button})$"))

    await first(night)
    await t.phase("discussion", 160)

    async def talk(p):
        if await p.says("^Close$"):
            await p.tap("^Close$")
        await p.wait("^Ready to vote", 40, on=True)
        await asyncio.sleep(1)
        await act(p, "ready to vote", "ready", lambda: p.tap("^Ready to vote"))

    await first(talk)
    await t.phase("voting")

    async def vote(p):
        target = g["votes"][p.name]
        want = t.by[target].user
        await p.wait("^Pick a name", 40)
        m, s = mode(p, "vote")
        if (p.name, "change") in g["sock"]:
            m, s, before = g["sock"][p.name, "change"]
            p.sock.set(m, "vote", s, False)
            await p.tap_name(before)
            await asyncio.sleep(0.5)
            await p.tap_name(target)  # while the first is on its way
            await p.tap(f"^Vote for {target}")
            return await follow(t, p, "vote", m, want)
        await p.tap_name(target)
        await p.wait(f"^Vote for {target}", 30, on=True)
        for _ in range(50):  # the pick is stored: only the lock is lost
            if (await t.me(p))["my_vote"]:
                break
            await asyncio.sleep(0.1)
        await act(
            p,
            "vote",
            "vote",
            lambda: p.tap(f"^Vote for {target}"),
            lock=True,
            want=want,
        )

    await first(vote)
    await t.phase("results")
    count = await play.counted_votes(t)
    meant = {t.by[n].user: t.by[v].user for n, v in g["votes"].items()}
    if count != meant:
        t.fault(f"the count {count}, meant {meant}")
    t.verdicts.append(f"g{ada.round} the count is as meant: {count == meant}")
    await play.ended(t, g)


FIVE = ["Ada", "Bea", "Cal", "Dan", "Eve"]


def sock_game(plan):
    return {
        "roles": dict(
            zip(
                FIVE,
                ["Seer", "Robber", "Troublemaker", "Drunk", "Werewolf"],
                strict=True,
            )
        ),
        "centre": ["Werewolf", "Villager", "Villager"],
        "acts": {"Ada": "Bea", "Bea": "Cal", "Cal": ["Ada", "Dan"], "Dan": 1, "Eve": 2},
        "votes": {"Ada": "Eve", "Bea": "Eve", "Cal": "Bea", "Dan": "Eve", "Eve": "Bea"},
        "lengths": {"night_wave_seconds": 150, "card_look_seconds": 120},
        "sock": plan,
    }


STAGES = ["ready", "night", "ready to vote", "vote"]


def turned(modes, s, by=0):
    """Each of the four others another way of losing it, another again at each stage."""
    return {
        (name, stage): (modes[(i + j + by) % len(modes)], s)
        for i, name in enumerate(FIVE[1:])
        for j, stage in enumerate(STAGES)
    }


EVENINGS["sock_cut"] = {
    "players": FIVE,
    "sock": True,
    "games": [sock_game(turned(CUTS, 5)), sock_game(turned(CUTS, 14, 1))],
}
EVENINGS["sock_cut_5"] = {
    "players": FIVE,
    "sock": True,
    "games": [sock_game(turned(CUTS, 5, 2))],
}
EVENINGS["sock_kept"] = {
    "players": FIVE,
    "sock": True,
    "games": [sock_game(turned(KEPT, 5))],
}
EVENINGS["sock_mute"] = {
    "players": FIVE,
    "sock": True,
    "games": [sock_game(turned(("no_reply", "dumb"), 0))],
}
CHANGES = [
    ("late", 4),
    ("late_reply", 4),
    ("unheard", 5),
    ("unanswered", 5),
    ("dumb", 0),
    ("no_reply", 0),
    ("silent_unheard", 5),
    ("late", 1),
]
BEFORE = {"Bea": "Cal", "Cal": "Dan", "Dan": "Ada", "Eve": "Dan"}
EVENINGS["sock_change"] = {
    "players": FIVE,
    "sock": True,
    "games": [
        sock_game(
            {
                (n, "change"): (*CHANGES[i + k], BEFORE[n])
                for i, n in enumerate(FIVE[1:])
            }
        )
        for k in (0, 4)
    ],
}
