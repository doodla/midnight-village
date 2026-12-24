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
                named = {"neutral": "tanner"}
                self.assertEqual({named.get(t, t) for t in teams}, set(game["winners"]))
                self.assertEqual(sorted(won), sorted(game["won"]))
                played += 1
        self.assertGreaterEqual(played, 24)


if __name__ == "__main__":
    unittest.main()
