"""The games phone-frames plays, moment by moment, at each table, and their names.

A table (`TABLES`, `just play-through --table <name>`) is its seats, its deck, the
phone's games as its host and its game as a guest. The bots are as many as the
table has seats but the phone's.

Three legs. The join leg: a cold load of a table's link, the name field, as a guest
would open it. The host leg: a cold load of 01, Start a table, 02, 03 set-up (a deck
change, Done), bots joining, then up to every game of the table, the phone's role set
at the deal (a DEBUG backend's `forced_assignment`, added to the app's own Start
request). The guest leg: a bot (Ada) makes the table, sets it up and deals through the
API; the phone opens the link, types its name, joins, and plays as a guest: the host's
name where a host's Start would be, the deck face up and not its to change, the deal
coming to it, Leave and who starts the next game on the end board, the host's Play again
bringing it back to 02. Each game: the deal, 04 (hold the card, Ready), the night (the
phone's turn, whatever its role, and a touch on its result), the talk (hold My night, Ready to vote), the vote (a
pick, Vote for), the end board's reveal, the next game.

phone-frames (no film) plays the join and host legs of `four` as it always has. A film
(`--film`) plays the host and guest legs and adds moments that only a reader of the
frames needs: the first seconds of 01, the clock on each screen that has one, the card
held while the night opens.

The script only names moments (`run.tap`, `run.event`, `run.rest`, ...) and asks the
table (`t`: the bots and the server, phone_frames.Table) for what the bots do. So the
same script lists its own moments without a browser (`names()`: `--list`, `--moments`).

It names the words it looks for by copy key (app_words.py: `say`, `starts`, `whole`),
read from the frontend being measured, so a reworded control needs no edit here. Only
what is not copy is written out: the bots' names, the roles (the server's names), the
names typed, and the moments' own names.
"""

import argparse
import asyncio
import re
from types import SimpleNamespace

from app_words import keys_only, ready_shows, say, starts, whole, worded
from tables import (  # noqa: F401
    GUEST,
    HOST_BOT,
    NAMES,
    TABLES,
    WORDS,
    Table,
    _NoTable,
)

# The table's own lengths (its settings): long enough that no stage ends by its clock.
# Window 1 at 0 closes like window 2, once the Doppelganger has chosen; no least window,
# so a night ends on its last choice, never on a clock the films' timing races.
LENGTHS = {
    # The server's longest: the slowed phone takes seconds to show a held face, and
    # the film holds it twice before the bots are ready (#263).
    "card_look_seconds": 120,
    "night_wave_seconds": 60,
    "night_min_window_seconds": 0,
    "night_doppelganger_window_seconds": 0,
    "discussion_seconds": 180,
    "voting_seconds": 120,
    # The bots read and open no socket: silent while a film holds, not gone.
    "disconnect_grace_seconds": 0,
}


def turns():
    """The phone's turn at night, by its role: (the step, the control, what it shows
    after). A role not here has nothing to choose: its night ends when the bots are
    done."""
    chosen, talk = say("NightCopy.chosen"), say("TalkCopy.readyToVote")
    return {
        "Drunk": [
            ("pick Left", starts("NightCopy.left"), [say("NightCopy.swapWith")]),
            ("Swap", starts("NightCopy.swapWith"), [chosen]),
        ],
        "Troublemaker": [
            ("pick Bea", "^Bea", [say("NightCopy.chooseMore")]),
            (
                "pick Cal",
                "^Cal",
                [say("NightCopy.swap", cards=n) for n in ("Bea", "Cal")],
            ),
            ("Swap", starts("NightCopy.swap"), [chosen]),
        ],
        "Seer": [
            ("pick Bea", "^Bea", [say("NightCopy.see", cards="Bea")]),
            ("See", starts("NightCopy.see"), [chosen, talk]),
        ],
        "Robber": [
            ("pick Bea", "^Bea", [say("NightCopy.swapWith", cards="Bea")]),
            ("Swap", starts("NightCopy.swapWith"), [chosen, talk]),
        ],
        "Doppelganger": [
            ("pick Bea", "^Bea", [say("NightCopy.copyCard", cards="Bea")]),
            (
                "Copy",
                starts("NightCopy.copyCard"),
                [say("NightCopy.copied"), chosen, talk],
            ),
        ],
    }


# The roles whose turn is window 1, before the bots' (backend/apps/onuw/engine/roles.py).
FIRST_WINDOW = {"Doppelganger"}
# A choice in window 2 brings its result at once, up by itself over the board until a
# touch anywhere; a window closing under it keeps the board until then (#330; spec:
# docs/specs/frontend/first-time-play.md, "The result is never lost to the dawn"). Its
# words only ("="): a picture of it is the whole board, whose card backs differ by game.
# The button under it; in a build without that, a screen reader's button over the board.
RESULT, OVER_BOARD = "NightCopy.joinTheTalk", "RoleSheetCopy.close"
# The phone's touch that puts it away, timed: the talk comes as the finger lifts.
AWAY = "night touch the result away -> talk"


def night_shows():
    """What each night board shows first, whatever the role."""
    return [
        say("NightCopy.chooseNone"),
        say("NightCopy.choose"),
        say("NightCopy.nothingToDo"),
        say("CommonCopy.nightTitle"),
        say("NightCopy.seerTitle"),
        say("NightCopy.swapWith"),
        say("NightCopy.copyCard"),
    ]


def filming(run):
    """Is this run a film's (both its passes)? Its extra moments are played then only."""
    return bool(getattr(run.args, "film", ""))


def legs(table, film):
    """The legs a run plays when no moment is named."""
    if not film:
        return {"join", "host"}
    return {"host", "guest"} if TABLES[table].guest else {"host"}


async def join_leg(run, t):
    code = await t.new_table()
    await run.cold(
        "first screen by a link (join)", f"/join/{code}", [say("JoinCopy.join")]
    )
    await run.rest("join screen")
    # No Join: the join screen's name field is focused as it opens, and on the headless
    # phone no touch then lets a name in (its input holds the letters, the app shows
    # none), so every Join here was a tap on a button that does nothing, timed as real
    # (moments.type_name now says so). The guest leg types it (type_name, `fresh`).


async def joins(run, t, table, bots, first, leg=""):
    """Each bot sitting down. At a counted table 02 counts them ("5 of 6"): words the
    tool waits for at every join, the last one too (an "anything changed" marker
    missed the sixth, and a guest's 02 has no control that changes). On the phone a
    join is a name in half a row and the count: about 1% of the screen."""
    for i, n in enumerate(bots):
        name, sit = f"{leg}02 {n} joins (socket)", (lambda n=n: t.join(n))
        if table.counted:
            words = ["=" + say("TableCopy.seated", d=first + i, n=table.seats)]
            await run.event(name, sit, words, share=0.008)
        else:
            await run.event(name, sit, ["~"])


async def host_leg(run, t, table, games):
    film = filming(run)
    await run.cold("first screen 01 (cold)", "/", [say("JoinCopy.startTable")])
    if film:
        await run.watch("01 its first seconds", 3)
    await run.rest("01 first screen")
    await run.type_name("Host")
    # Words, not the QR code: a step's answer is pictured, and each table's code differs.
    await run.tap(
        "Start a table -> 02",
        whole("JoinCopy.startTable"),
        [say("TableCopy.needPlayers"), say("TableCopy.scan")],
        screen=True,
    )
    await run.rest("02 table, alone")
    bots = table.bots()
    if table.counted:
        await run.event(
            "02 the number of seats is set (socket)",
            lambda: t.settings({"seats": table.seats}),
            ["=" + say("TableCopy.seated", d=1, n=table.seats)],
        )
        await joins(run, t, table, bots, 2)
    else:
        # Names are not in the semantics; the button says what the table needs.
        # Dan is the fourth: "Start the game" already shows from the third on.
        joined = {"Bea": "~", "Cal": "!" + say("TableCopy.needPlayers"), "Dan": "~"}
        for n in bots:
            await run.event(
                f"02 {n} joins (socket)", lambda n=n: t.join(n), [joined.get(n, "~")]
            )
    await run.rest(f"02 table, {WORDS[table.seats]} seated")
    # The deck panel is one button; its "Edit" is at the top right.
    await run.tap(
        "Edit -> 03 set-up",
        starts("TableCopy.editDeck") + "\\s",
        [say("DeckCopy.chips[1]")],
        at=(0.92, 0.15),
        screen=True,
    )
    await run.rest("03 set-up")
    take_out = say("SpokenCopy.takeOut", role="Minion")
    await run.tap("03 add a Minion", "^Minion$", [take_out])
    await run.tap(
        "03 take it out",
        starts("SpokenCopy.takeOut", role="Minion"),
        ["!" + take_out],
    )
    await run.tap(
        "Done -> 02",
        starts("DeckCopy.done"),
        [say("TableCopy.start"), say("TableCopy.needMore")],
        screen=True,
    )
    # The table's own lengths and deck, set once the set-up page is closed.
    await t.settings({"deck": "custom", "roles": table.deck, **LENGTHS})
    for g, (mine, theirs, centre) in enumerate(table.games[:games], 1):
        t.force(mine, dict(zip(bots, theirs, strict=False)), centre)
        await game(run, t, f"g{g} {mine}", mine, table)


async def guest_leg(run, t, table):
    """The phone as a guest from the link to the next game; Ada hosts."""
    code = await t.new_table()
    if table.counted:
        await t.host_settings({"seats": table.seats})
    await run.cold(
        "guest: first screen by a link", f"/join/{code}", [say("JoinCopy.join")]
    )
    await run.rest("guest: join screen")
    await run.type_name(GUEST, fresh=True)
    # The host's name heads a guest's 02 (not in the semantics); Leave is its one control.
    await run.tap(
        "guest: Join -> 02",
        whole("JoinCopy.join"),
        [say("CommonCopy.leave")],
        screen=True,
    )
    await run.rest("guest: 02 the host's name, no Start, no Edit")
    bots = table.bots(guest=True)
    await joins(run, t, table, bots[1:], 3, "guest: ")
    await run.rest(f"guest: 02 table, {WORDS[table.seats]} seated")
    # What the host's Done does to a guest's 02: the deck arrives, face up.
    await run.event(
        "guest: 02 the host sets the deck (socket)",
        lambda: t.host_settings({"deck": "custom", "roles": table.deck, **LENGTHS}),
        [
            f"={say('DeckCopy.talk')} "
            + say("DeckCopy.minutes", n=LENGTHS["discussion_seconds"] // 60)
        ],
        # Only the deck's panel changes: a small share of the screen.
        share=0.005,
    )
    await run.rest("guest: 02 the deck as the host set it")
    mine, theirs, centre = table.guest
    t.force(mine, dict(zip(bots, theirs, strict=False)), centre)
    await game(run, t, f"guest {mine}", mine, table, guest=True)


async def game(run, t, tag, mine, table, guest=False):
    film = filming(run)
    look_first, talk = say("CardCopy.readyLocked"), say("TalkCopy.readyToVote")
    if guest:
        await run.event(
            f"{tag}: the host deals -> 04", t.host_start, [look_first], most=12
        )
    else:
        await run.tap(
            f"{tag}: Start the game -> deal -> 04",
            starts("TableCopy.start"),
            [look_first],
            screen=True,
        )
    await t.all_open()
    await run.rest(f"{tag}: 04 your card")
    if film:
        await run.watch(f"{tag}: 04 its clock", 3)
    await run.tap(
        f"{tag}: 04 hold the card",
        starts("SpokenCopy.hidden", target=say("CardCopy.headline")),
        [say("CardCopy.ready")],
        # As a person holds: until the card has counted as looked at. On the
        # slowed phone the face shows about 1.2 s after the touch and its timers
        # run up to 1 s late, so 1.6 s raced the count (seen 2.3 s in the app):
        # lost, the phone stayed on 04 and every later moment measured a
        # different screen than it named. Now a lost hold stops the run
        # (moments.py: its answer, Ready, is not where the map pass saw it).
        hold=3.5,
        tolerate=True,
    )
    await run.tap(
        f"{tag}: 04 Ready",
        starts("CardCopy.ready"),
        ready_shows(table),
        tolerate=True,
    )
    await run.event(
        f"{tag}: 04 -> night (others ready)",
        lambda: t.all_ready(look=True),
        night_shows(),
        # A film holds the card face up while the night opens, as a player does.
        held=f"{tag}: 04 hold the card" if film else None,
    )
    await run.rest(f"{tag}: night {mine}", 2.5)
    turn = turns().get(mine, [])
    if film and turn:
        # A phone with nothing to choose holds no window open: its night ends once
        # the bots have chosen, which they do when its moment starts (below).
        await run.watch(f"{tag}: night its clock", 3)
    started = []

    def night():
        if not started:
            started.append(t.night())
        return started[0]

    if turn:
        night()
    for step, control, shows in turn[:-1]:
        await run.tap(f"{tag}: night {step}", control, shows, tolerate=True)
    if turn and mine in FIRST_WINDOW:
        step, control, shows = turn[-1]
        await run.tap(f"{tag}: night {step}", control, shows, tolerate=True)
    elif turn:
        # The bots choose first, so the phone's last choice ends the night (no least
        # window: LENGTHS): its tap lasts until its result is up, and the touch that
        # puts it away until the talk has come. Timed by quiet alone, the talk fell
        # inside the Swap's burst in one film and after it in another: 49% of the
        # screen, ranked above a broken end board.
        bots = night()
        if bots is not None:
            await bots
        step, control, _shows = turn[-1]
        await run.tap(
            f"{tag}: night {step}",
            control,
            ["=" + say(worded(RESULT, OVER_BOARD))],
            tolerate=True,
            screen=True,
        )
        await run.tap(
            f"{tag}: {AWAY}", whole(worded(RESULT, OVER_BOARD)), [talk], screen=True
        )
    if turn:
        # The talk is already there (the last tap's answer): only checked here.
        await run.wait(f"{tag}: night -> talk", night, [talk])
    elif film:
        await run.wait(f"{tag}: night -> talk (window closes)", night, [talk])
    else:
        await run.event(f"{tag}: night -> talk (window closes)", night, [talk])
    await run.rest(f"{tag}: 08 talk", 4)
    if film:
        await run.watch(f"{tag}: 08 its clock", 3)
    await run.tap(
        f"{tag}: 08 hold My night",
        re.escape(say("TalkCopy.myNight")),
        [talk],
        hold=1.5,
        tolerate=True,
    )
    await run.tap(
        f"{tag}: 08 Ready to vote",
        starts("TalkCopy.readyToVote"),
        ready_shows(table),
        tolerate=True,
    )
    await run.event(
        f"{tag}: 08 -> 09 vote (others ready)",
        lambda: t.all_ready("discussion"),
        [say("VoteCopy.headline"), say("VoteCopy.pickName")],
    )
    await run.rest(f"{tag}: 09 vote", 3)
    if film:
        await run.watch(f"{tag}: 09 its clock", 3)
    await run.tap(
        f"{tag}: 09 pick Bea",
        "^Bea",
        [say("VoteCopy.voteFor", name="Bea")],
        tolerate=True,
    )
    await run.tap(
        f"{tag}: 09 Vote for",
        starts("VoteCopy.voteFor"),
        [say("VoteCopy.progress", d=1, n=table.seats)],
        tolerate=True,
    )
    # A guest's end board has Leave and who starts the next game where the host's Play again is
    # (words only: its torn Leave is not where a screen reader's board puts it).
    if guest:
        foot = ["=" + say("EndCopy.hostDealsNext", host=HOST_BOT)]
    else:
        foot = [say("EndCopy.playAgain")]
    await run.event(f"{tag}: 09 -> end board reveal", t.all_lock, foot)
    await run.rest(f"{tag}: 12 end board", 3)
    if film:
        await run.story(
            f"{tag}: 12 What happened, step by step", starts("EndCopy.whatHappened")
        )
    if guest:
        await run.event(
            f"{tag}: the host plays again -> 02",
            t.host_play_again,
            [say("TableCopy.scan")],
            most=12,
        )
    else:
        await run.tap(
            f"{tag}: Play again -> 02",
            starts("EndCopy.playAgain"),
            [say("TableCopy.start")],
            screen=True,
        )
    await run.rest(f"{tag}: 02 table again", 2)


# ---- the moments by name, without a browser ------------------------------------------

# The kinds a verdict compares (a screen at rest has no answer to time).
TIMED = ("tap", "event", "cold")


class _Names:
    """A run that only notes each moment's name, kind and leg."""

    def __init__(self, leg, film=False):
        self.leg, self.found = leg, []
        self.args = SimpleNamespace(film="film" if film else "")

    def _note(self, name, kind):
        self.found.append({"name": name, "kind": kind, "leg": self.leg})

    async def cold(self, name, *_a, **_k):
        self._note(name, "cold")

    async def rest(self, name, *_a, **_k):
        self._note(name, "screen")

    async def watch(self, name, *_a, **_k):
        self._note(name, "watch")

    async def story(self, name, *_a, **_k):
        self._note(name, "watch")

    async def tap(self, name, *_a, **_k):
        self._note(name, "tap")

    async def event(self, name, *_a, **_k):
        self._note(name, "event")

    async def wait(self, name, *_a, **_k):
        self._note(name, "wait")

    async def type_name(self, *_a, **_k):
        return None


def names(games=3, table="four", film=False, played=None):
    """Every moment of the script at `table`, in order: [{name, kind, leg}]. `played`:
    the legs (default: as `legs` says)."""
    at = TABLES[table]
    played = played or legs(table, film)

    async def walk():
        found = []
        if "join" in played:
            run = _Names("join", film)
            await join_leg(run, _NoTable())
            found += run.found
        if "host" in played:
            run = _Names("host", film)
            await host_leg(run, _NoTable(), at, games)
            found += run.found
        if "guest" in played and at.guest:
            run = _Names("guest", film)
            await guest_leg(run, _NoTable(), at)
            found += run.found
        return found

    with keys_only():
        return asyncio.run(walk())


def pick(wanted, games, table="four", film=False):
    """The moments named by `wanted` (comma-separated, each a case-insensitive part of
    a name), and the fewest games that reach them all. A word that names nothing is a
    LookupError that lists the names."""
    every = names(max(len(TABLES[table].games), games), table, film)
    timed = [m for m in every if m["kind"] in TIMED]
    if not wanted:
        chosen = [m for m in timed if _game(m) <= games]
        return chosen, games
    chosen, missing = [], []
    for word in [w.strip() for w in wanted.split(",") if w.strip()]:
        hits = [m for m in timed if word.lower() in m["name"].lower()]
        if not hits:
            missing.append(word)
        # Within the games asked for, unless a word names only a later game.
        inside = [m for m in hits if _game(m) <= games] or hits
        chosen += [m for m in inside if m not in chosen]
    if missing:
        raise LookupError(
            f"no moment is named {', '.join(repr(w) for w in missing)}. The moments"
            " (`--list`):\n" + listing(every)
        )
    order = [m["name"] for m in every]
    chosen.sort(key=lambda m: order.index(m["name"]))
    return chosen, max(_game(m) for m in chosen)


def _game(moment):
    name = moment["name"]
    return int(name[1]) if name[:1] == "g" and name[1:2].isdigit() else 0


def listing(moments):
    return "\n".join(
        f"  {m['kind']:6} {m['name']}" for m in moments if m["kind"] in TIMED
    )


# Each moment in the owner's words (`just speed-verdict`'s sentence), by its name
# without the game ("g1 Drunk: ") or the leg ("guest: ").
PLAIN = {
    "first screen by a link (join)": "opening a table's link",
    "first screen by a link": "opening a table's link",
    "first screen 01 (cold)": "opening the app",
    "Start a table -> 02": "Start a table",
    "Join -> 02": "Join",
    "02 the number of seats is set (socket)": "the number of seats arriving",
    **{f"02 {n} joins (socket)": "a friend joining" for n in NAMES},
    "02 the host sets the deck (socket)": "the host's deck arriving",
    "Edit -> 03 set-up": "opening the set-up",
    "03 add a Minion": "adding a role",
    "03 take it out": "taking a role out",
    "Done -> 02": "Done on the set-up",
    "Start the game -> deal -> 04": "Start the game",
    "the host deals -> 04": "the deal arriving",
    "04 hold the card": "holding your card",
    "04 Ready": "Ready on your card",
    "04 -> night (others ready)": "the night arriving",
    "night pick Left": "picking a card at night",
    "night pick Bea": "picking a player at night",
    "night pick Cal": "picking a player at night",
    "night Swap": "Swap at night",
    "night See": "See at night",
    "night Copy": "Copy at night",
    AWAY: "putting the night's result away",
    "night -> talk (window closes)": "the talk arriving",
    "08 hold My night": "holding My night",
    "08 Ready to vote": "Ready to vote",
    "08 -> 09 vote (others ready)": "the vote arriving",
    "09 pick Bea": "picking a name to vote",
    "09 Vote for": "Vote for",
    "09 -> end board reveal": "the end board arriving",
    "Play again -> 02": "Play again",
    "the host plays again -> 02": "the next game arriving",
}


def plain(name):
    """The owner's words for a moment (its name when it has none yet)."""
    return PLAIN.get(name.split(": ", 1)[-1], name)


def describe(table=None):
    """Every table's moments (or one table's): what a film plays, every kind, and
    which of them phone-frames (no film) leaves out."""
    out = [
        "The moments of each table, in order, as `--moments` names the timed ones (a"
        "\npart of a name is enough: 'hold the card' is each game's hold; with"
        "\n`--moments`, only the games they need are played). A film plays the host and"
        "\nguest legs, without the moments marked (no film); phone-frames plays the"
        "\njoin and host legs (`four`, games 1 to 3, by default), without those marked"
        "\n(film)."
    ]
    for name in [table] if table else TABLES:
        at = TABLES[name]
        plain_run = {m["name"] for m in names(len(at.games), name, False)}
        out.append(f"\n{name}: {at} (the phone: {', '.join(at.roles())})")
        filmed = names(len(at.games), name, True)
        shot = {m["name"] for m in filmed}
        for m in names(0, name, False, {"join"}) + filmed:
            mark = "" if m["name"] in plain_run else "  (film)"
            mark = mark if m["name"] in shot else "  (no film)"
            out.append(f"  {m['leg']:5} {m['kind']:6} {m['name']}{mark}")
    return "\n".join(out)


if __name__ == "__main__":
    a = argparse.ArgumentParser(description="the moments of each table")
    a.add_argument("--table", default="", choices=["", *TABLES])
    known, _ = a.parse_known_args()
    print(describe(known.table or None))
