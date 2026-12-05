"""The tables `just play-through` sits at (tool/phone_frames/tables.py, `TABLES`).

Every role with a night turn, read from the server's own role registry
(backend/apps/onuw/engine/roles.py: a role whose `wave` is not None), is the filmed
phone's role in some game of some table, so a role added to the server cannot be left
out of the film; the Seer among them at a table of four (her "or" between the players
and the centre, the owner's fault at 4 players). Each table seats as many bots as it
has seats but the phone's, deals each game from its own deck, and names each moment
once. Some card dealt to a player chooses at night in every game, or that night ends as
it opens (its least window is 0) and the phone never shows it. Each night ends on the
phone's last choice, after the bots': its result comes up by itself and the board stays
until a touch puts it away, and that touch lasts until the talk has come (#330); a
phone with nothing to choose films the bots ending its night (one film caught the talk
inside the Swap, another after it: 49% of the screen).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import collections
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import by_path  # noqa: E402

FRAMES = ROOT / "tool" / "phone_frames"
ROLES = ROOT / "backend" / "apps" / "onuw" / "engine" / "roles.py"
sys.path.insert(0, str(FRAMES))
import script  # noqa: E402


def keyed(how, *args, **values):
    """What the script looks for, walked without a browser: the copy key itself."""
    with script.keys_only():
        return how(*args, **values)


TURNS = keyed(script.turns)


def server_roles():
    """The server's role registry, loaded from its file (pure Python, no Django)."""
    module = by_path.load(ROLES, "onuw_roles", keep=True)
    return module.ROLE_REGISTRY


def line_of(text, name="tables.py"):
    for n, line in enumerate((FRAMES / name).read_text().splitlines(), 1):
        if text in line:
            return n
    return 1


def played_nights(at, film):
    """Every game of table `at` played without a browser: the night's moments and the
    bots' night, in the order they happened."""
    import asyncio

    log = []

    async def triggered(trigger):
        got = trigger()
        if got is not None:
            await got

    class Notes(script._Names):
        async def rest(self, name, *_a, **_k):
            log.append(("rest", name))

        async def tap(self, name, pattern, final, **k):
            log.append(("tap", name, tuple(final), k.get("screen", False), pattern))

        async def wait(self, name, trigger, *_a, **_k):
            log.append(("moment", name))
            await triggered(trigger)

        async def event(self, name, trigger, *_a, **_k):
            log.append(("moment", name))
            await triggered(trigger)

    class Bots(script._NoTable):
        def night(self):
            log.append(("bots start",))

            async def choose():
                await asyncio.sleep(0.01)
                log.append(("bots",))

            return asyncio.ensure_future(choose())

    async def both():
        await script.host_leg(Notes("host", film), Bots(), at, len(at.games))
        if at.guest:
            await script.guest_leg(Notes("guest", film), Bots(), at)

    with script.keys_only():
        asyncio.run(both())
    return log


def nights(log):
    """(the index of each night's still, the index its bots started at)."""
    stills = [i for i, e in enumerate(log) if e[0] == "rest" and ": night " in e[1]]
    starts = [i for i, e in enumerate(log) if e == ("bots start",)]
    assert len(stills) == len(starts), (stills, starts)
    return list(zip(stills, starts, strict=True))


class EveryNightTurnIsFilmed(unittest.TestCase):
    def test_every_role_with_a_night_turn_is_the_phones_in_some_game(self):
        woken = sorted(n for n, r in server_roles().items() if r.wave is not None)
        self.assertIn("Seer", woken)
        played = {role for t in script.TABLES.values() for role in t.roles()}
        for role in woken:
            with self.subTest(role=role):
                self.assertIn(
                    role,
                    played,
                    f"tool/phone_frames/tables.py:{line_of('TABLES = {')}: the"
                    f" {role} wakes at night ({ROLES.relative_to(ROOT)}) but is the"
                    " phone's role in no table's games, so no film shows its night."
                    f" Fix: add a game of {role} to a table whose deck has it (and its"
                    " taps to TURNS if it chooses).",
                )

    def test_the_seer_is_the_phones_role_at_a_table_of_four(self):
        fours = [n for n, t in script.TABLES.items() if t.seats == 4]
        self.assertTrue(
            any("Seer" in script.TABLES[n].roles() for n in fours),
            f"tool/phone_frames/tables.py:{line_of('TABLES = {')}: no table of"
            " 4 seats has a game with the phone as the Seer. Fix: add one to `four`.",
        )

    def test_a_role_that_chooses_has_its_taps(self):
        kinds = {"Werewolf", "Villager", "Minion", "Mason", "Insomniac"}
        for name, table in script.TABLES.items():
            for role in table.roles():
                with self.subTest(table=name, role=role):
                    self.assertTrue(
                        role in TURNS or role in kinds,
                        f"tool/phone_frames/script.py:{line_of('def turns(', 'script.py')}:"
                        f" the phone is the {role} at `{name}` but TURNS has no taps"
                        " for it. Fix: add its night's taps to TURNS.",
                    )


class EachTable(unittest.TestCase):
    def test_the_bots_are_as_many_as_the_seats_but_the_phones(self):
        for name, table in script.TABLES.items():
            with self.subTest(table=name):
                self.assertEqual(len(table.bots()), table.seats - 1)
                self.assertEqual(len(table.bots(guest=True)), table.seats - 1)
                self.assertEqual(table.bots(guest=True)[0], script.HOST_BOT)
                self.assertNotIn(script.HOST_BOT, table.bots())

    def test_a_game_that_does_not_fit_its_deck_is_refused(self):
        with self.assertRaises(ValueError):
            script.Table(
                "3 seats", 3, {"Werewolf": 2, "Seer": 1}, [("Seer", ["Werewolf"], [])]
            )

    def test_the_owners_table_is_six_seats_and_eight_kinds_of_role(self):
        owners = script.TABLES["owners"]
        self.assertEqual(owners.seats, 6)
        self.assertEqual(len(owners.deck), 8)
        self.assertEqual(owners.deck["Werewolf"], 2)

    def test_each_moment_is_named_once_at_every_table_film_or_not(self):
        for name, table in script.TABLES.items():
            for film in (False, True):
                found = script.names(len(table.games), name, film)
                twice = [
                    n
                    for n, c in collections.Counter(m["name"] for m in found).items()
                    if c > 1
                ]
                with self.subTest(table=name, film=film):
                    self.assertEqual(twice, [])

    def test_each_join_at_a_counted_table_waits_for_its_count_in_words(self):
        seen = []

        class Notes(script._Names):
            async def event(self, name, trigger, markers, **_k):
                if "joins" in name:
                    seen.append(markers)

        import asyncio

        run = Notes("host", film=True)
        owners = script.TABLES["owners"]
        with script.keys_only():
            asyncio.run(script.host_leg(run, script._NoTable(), owners, 1))
        count = [
            ["=" + keyed(script.say, "TableCopy.seated", d=n, n=6)] for n in range(2, 7)
        ]
        self.assertEqual(seen, count)

    def test_a_phone_with_nothing_to_choose_films_the_bots_ending_its_night(self):
        for name, at in script.TABLES.items():
            for film in (False, True):
                log = played_nights(at, film)
                for still, start in nights(log):
                    mine = log[still][1].split(": night ")[1]
                    if mine in TURNS:
                        continue
                    with self.subTest(table=name, film=film, game=log[still][1]):
                        self.assertEqual(log[start - 1][0], "moment")
                        self.assertIn("night -> talk", log[start - 1][1])

    def test_every_night_has_someone_who_chooses_so_it_waits_to_be_seen(self):
        self.assertEqual(script.LENGTHS["night_min_window_seconds"], 0)
        for name, at in script.TABLES.items():
            for mine, theirs, _centre in at.games + ([at.guest] if at.guest else []):
                dealt = [mine, *theirs]
                with self.subTest(table=name, game=mine):
                    self.assertTrue(
                        any(r in TURNS for r in dealt) or dealt.count("Werewolf") == 1,
                        f"tool/phone_frames/tables.py:{line_of('TABLES = {')}: in"
                        f" `{name}`'s game of {mine} nobody dealt a card chooses at"
                        " night, so the night ends as it opens (its least window is"
                        " 0) and the phone never shows it. Fix: deal a bot a role in"
                        " TURNS or a lone Werewolf.",
                    )

    def test_the_phones_last_choice_ends_the_night_and_a_touch_puts_its_result_away(
        self,
    ):
        self.assertEqual(script.LENGTHS["night_min_window_seconds"], 0)
        for name, at in script.TABLES.items():
            for film in (False, True):
                log = played_nights(at, film)
                for tag, mine in {
                    (e[1].split(": night ")[0], e[1].split(": night ")[1])
                    for e in log
                    if e[0] == "rest" and ": night " in e[1]
                }:
                    away = [e for e in log if e[1:2] == (f"{tag}: {script.AWAY}",)]
                    if mine not in TURNS or mine in script.FIRST_WINDOW:
                        with self.subTest(table=name, film=film, game=tag):
                            self.assertEqual(away, [])
                        continue
                    last = f"{tag}: night {TURNS[mine][-1][0]}"
                    at_tap = next(i for i, e in enumerate(log) if e[1:2] == (last,))
                    with self.subTest(table=name, film=film, game=tag):
                        before = log[:at_tap]
                        started = max(
                            i for i, e in enumerate(before) if e == ("bots start",)
                        )
                        self.assertIn(("bots",), before[started:])
                        self.assertEqual(
                            log[at_tap][2:4],
                            (("=" + keyed(script.say, script.RESULT),), True),
                        )
                        self.assertEqual(
                            log[at_tap + 1],
                            (
                                "tap",
                                f"{tag}: {script.AWAY}",
                                (keyed(script.say, "TalkCopy.readyToVote"),),
                                True,
                                keyed(script.whole, script.RESULT),
                            ),
                        )

    def test_the_touch_that_puts_a_result_away_has_the_owners_words(self):
        self.assertIn(script.AWAY, script.PLAIN)

    def test_phone_frames_plays_four_as_before_and_a_film_adds_the_guest(self):
        self.assertEqual(script.legs("four", False), {"join", "host"})
        self.assertEqual(script.legs("four", True), {"host", "guest"})
        plain = [m["name"] for m in script.names(3)]
        self.assertFalse(any("its clock" in n or "guest" in n for n in plain))


if __name__ == "__main__":
    unittest.main()
