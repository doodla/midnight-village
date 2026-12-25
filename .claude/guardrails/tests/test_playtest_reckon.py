"""The playtest bench's own reckoning of a game (tool/playtest/reckon.py) against the
reference games traced by hand (backend/tests/onuw/data/reference_games.json): the final
cards, who dies, which teams win and who wins. The bench judges real games by it, so a
slip here would be a false alarm, or a missed fault.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import by_path  # noqa: E402

reckon = by_path.load(ROOT / "tool" / "playtest" / "reckon.py")
GAMES = json.loads((ROOT / "backend/tests/onuw/data/reference_games.json").read_text())


def acts(game):
    """The reference game's choices as reckon.py reads them, by seat."""
    ch, out = game["ch"], {}
    by_role = {"Robber": "robber", "Troublemaker": "troublemaker", "Drunk": "drunk"}
    for seat, role in enumerate(game["dealt"]):
        if role == "Doppelganger":
            out[seat] = {"copy": ch["doppel_target"], "then": ch.get("doppel_follow")}
        elif role in by_role:
            out[seat] = ch.get(by_role[role])
    return out


class ReferenceGames(unittest.TestCase):
    def test_every_traced_game_ends_as_traced(self):
        played = 0
        for game in GAMES:
            if "winners" not in game:
                continue
            with self.subTest(game["num"], title=game["title"]):
                dealt = dict(enumerate(game["dealt"]))
                cards, centre, copied = reckon.night(dealt, game["center"], acts(game))
                self.assertEqual(list(cards.values()), game["final"])
                self.assertEqual(centre, game["final_center"])
                votes = {int(k): v for k, v in game["votes"].items()}
                dead = reckon.deaths(votes, cards, copied)
                self.assertEqual(sorted(dead), sorted(game["dead"]))
                teams, won = reckon.winners(cards, copied, dead)
                self.assertEqual(teams, set(game["winners"]))
                self.assertEqual(sorted(won), sorted(game["won"]))
                played += 1
        self.assertGreaterEqual(played, 24)


class OwnCardLine(unittest.TestCase):
    """What the end board says of a player's own card, from the choices of the night."""

    DEALT = {
        "Ada": "Robber",
        "Bea": "Seer",
        "Cal": "Troublemaker",
        "Dan": "Drunk",
        "Eve": "Villager",
    }

    def says(self, name, acts, dealt=None):
        dealt = dealt or self.DEALT
        cards, _, copied = reckon.night(dealt, ["Werewolf", "Mason", "Tanner"], acts)
        return reckon.own_line(name, dealt, cards, copied, acts)

    def test_a_card_nobody_moved_stayed(self):
        line = self.says("Cal", {"Cal": ("Ada", "Bea")})
        self.assertRegex("Your card stayed: you are still the Troublemaker.", line)

    def test_one_swap_names_who_did_it_and_the_other_side(self):
        for name, acts, words in (
            ("Ada", {"Ada": "Bea"}, "You swapped with Bea: you are now the Seer."),
            (
                "Bea",
                {"Ada": "Bea"},
                "Robber Ada swapped with you: you are now the Robber.",
            ),
            (
                "Bea",
                {"Cal": ("Eve", "Bea")},
                "Troublemaker Cal swapped you and Eve: you are now the Villager.",
            ),
            (
                "Dan",
                {"Dan": 1},
                "You swapped with a center card: you are now the Mason.",
            ),
        ):
            with self.subTest(words):
                self.assertRegex(words, self.says(name, acts))

    def test_a_card_that_came_back_is_two_swaps_not_stayed(self):
        line = self.says("Ada", {"Ada": "Bea", "Cal": ("Ada", "Bea")})
        self.assertRegex("You were Robber, now Robber: 2 swaps.", line)
        self.assertNotRegex("Your card stayed: you are still the Robber.", line)

    def test_a_doppelganger_who_copied_a_robber_swaps_first(self):
        dealt = {"Ada": "Doppelganger", "Bea": "Robber", "Cal": "Seer"}
        acts = {"Ada": {"copy": "Bea", "then": "Cal"}, "Bea": "Ada"}
        self.assertRegex(
            "You were Doppelganger, now Robber: 2 swaps.", self.says("Ada", acts, dealt)
        )
        self.assertRegex(
            "Doppelganger Ada swapped with you: you are now the Doppelganger.",
            self.says("Cal", acts, dealt),
        )


if __name__ == "__main__":
    unittest.main()
