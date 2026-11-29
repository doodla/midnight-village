"""The tables `just play-through` sits at (tool/phone_frames/tables.py, `TABLES`).

Every role with a night turn, read from the server's own role registry
(backend/apps/onuw/engine/roles.py: a role whose `wave` is not None), is the filmed
phone's role in some game of some table, so a role added to the server cannot be left
out of the film; the Seer among them at a table of four (her "or" between the players
and the centre, the owner's fault at 4 players). Each table seats as many bots as it
has seats but the phone's, deals each game from its own deck, and names each moment
once.

Run with: python3 -m unittest discover -s .claude/guardrails/tests
"""

import collections
import importlib.util
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
FRAMES = ROOT / "tool" / "phone_frames"
ROLES = ROOT / "backend" / "apps" / "onuw" / "engine" / "roles.py"
sys.path.insert(0, str(FRAMES))
import script  # noqa: E402


def server_roles():
    """The server's role registry, loaded from its file (pure Python, no Django)."""
    spec = importlib.util.spec_from_file_location("onuw_roles", ROLES)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module.ROLE_REGISTRY


def line_of(text, name="tables.py"):
    for n, line in enumerate((FRAMES / name).read_text().splitlines(), 1):
        if text in line:
            return n
    return 1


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
                        role in script.TURNS or role in kinds,
                        f"tool/phone_frames/script.py:{line_of('TURNS = {', 'script.py')}:"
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

    def test_each_join_at_a_counted_table_waits_for_the_seats_left_in_words(self):
        seen = []

        class Notes(script._Names):
            async def event(self, name, trigger, markers, **_k):
                if "joins" in name:
                    seen.append(markers)

        import asyncio

        run = Notes("host", film=True)
        owners = script.TABLES["owners"]
        asyncio.run(script.host_leg(run, script._NoTable(), owners, 1))
        self.assertEqual(
            seen, [["Need 4 more"], ["Need 3 more"], ["Need 2 more"], ["Need 1 more"], ["Start the game"]]
        )

    def test_phone_frames_plays_four_as_before_and_a_film_adds_the_guest(self):
        self.assertEqual(script.legs("four", False), {"join", "host"})
        self.assertEqual(script.legs("four", True), {"host", "guest"})
        plain = [m["name"] for m in script.names(3)]
        self.assertFalse(any("its clock" in n or "guest" in n for n in plain))


if __name__ == "__main__":
    unittest.main()
