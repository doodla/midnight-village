"""`just deal-effects` names the programs the deal built late and those drawn ahead for it."""

import asyncio
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool" / "phone_frames"))
import deal_effects


def picture(at, used, made=(), page=True):
    return {"page": page, "at": at, "ms": 2, "made": list(made), "used": list(used)}


PROGRAMS = [{"text": "uniform sampler2D a; in vec3 position;", "blend": "off"}] * 6
TABLE = picture(1, [0], [0])
DEALT = 10


class Deal(unittest.TestCase):
    def told(self, *pictures):
        return {"programs": PROGRAMS, "pictures": [TABLE, *pictures]}

    def read(self, *pictures):
        told = self.told(*pictures)
        found = deal_effects.read(told, DEALT, 20)
        return found, *deal_effects.said(told, found)

    def test_all_drawn_ahead_passes(self):
        found, words, code = self.read(
            picture(2, [0, 1], [1], page=False),
            picture(3, [1, 2], [2], page=False),
            picture(11, [0, 1, 2]),
        )
        self.assertEqual((found["need"], found["had"]), ([0, 1, 2], [0]))
        self.assertEqual((found["late"], found["adds"]), ([], [[1], [2]]))
        self.assertIn("without what was drawn ahead: 2", words)
        self.assertEqual(code, 0)

    def test_a_program_built_in_the_deal_is_named(self):
        found, words, code = self.read(
            picture(2, [1], [1], page=False), picture(11, [1, 3], [3])
        )
        self.assertEqual((found["late"], found["late_ms"]), ([3], 2))
        self.assertIn("missing: leaning box, picture, blend off", words)
        self.assertEqual(code, 1)

    def test_a_picture_that_adds_nothing_the_deal_needs_is_only_counted(self):
        for used in ([4], [0], [1]):
            found, words, code = self.read(
                picture(2, [1], [1], page=False),
                picture(3, used, page=False),
                picture(11, [0, 1]),
            )
            self.assertEqual((found["adds"], code), ([[1], []], 0), used)
            self.assertIn("drawn ahead: 2 pictures, 1 with", words)
            self.assertNotIn("picture 2:", words)

    def test_what_the_table_drew_itself_is_not_counted_for_the_moments(self):
        found, _, _ = self.read(
            picture(2, [1], [1], page=False), picture(3, [1]), picture(11, [1])
        )
        self.assertEqual((found["had"], found["adds"]), ([1], [[]]))

    def test_nothing_drawn_ahead_is_said_and_what_follows_the_deal_is_not_it(self):
        found, words, code = self.read(picture(11, [1], [1]), picture(25, [5], [5]))
        self.assertEqual(found["late"], [1])
        self.assertIn("drawn ahead: 0 pictures", words)
        self.assertEqual(code, 1)

    def test_the_deal_waits_until_the_table_has_drawn_ahead(self):
        done = []

        async def quiet():
            done.append("quiet")

        async def tap(name, *args, **kwargs):
            done.append((name, args, kwargs))
            return "drawn"

        acting = deal_effects.after_quiet(tap, quiet, "deal -> 04")
        self.assertEqual(asyncio.run(acting("Edit", 1)), "drawn")
        self.assertEqual(done, [("Edit", (1,), {})])
        asyncio.run(acting("Start the game -> deal -> 04", 2, most=3))
        self.assertEqual(
            done[1:], ["quiet", ("Start the game -> deal -> 04", (2,), {"most": 3})]
        )


if __name__ == "__main__":
    unittest.main()
