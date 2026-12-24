"""The hand-over's screen sweep (tool/handover_sweep.py): which states, and what is no pass.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import re
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import handover_sweep


def shots(changed=(), new=(), missing=()) -> dict:
    return {"changed": list(changed), "new": list(new), "missing": list(missing)}


class Chosen(unittest.TestCase):
    def test_at_most_25_the_new_first_then_every_screen_in_turn(self):
        many = [f"06-night-{n}" for n in range(40)] + ["04-card-a", "12-end"]
        got = handover_sweep.chosen(shots(many, ["05-wait"]))
        self.assertEqual(len(got), 25)
        self.assertEqual(got[:4], ["05-wait", "06-night-0", "04-card-a", "12-end"])

    def test_a_larger_texts_state_is_swept_as_its_twin_and_a_kit_page_not_at_all(self):
        found = ["12-end-text-1.6", "12-end", "c-chips", "04-card-x1.3"]
        self.assertEqual(handover_sweep.chosen(shots(found)), ["12-end", "04-card"])

    def test_the_names_find_a_state_at_rest_and_held_and_no_longer_named_one(self):
        named = re.compile(handover_sweep.command(["06-night"])[-1])
        for name in ("06-night", "06-night at rest", "06-night-x1.3 held 360x640"):
            self.assertTrue(named.search(name), name)
        self.assertFalse(named.search("06-night-board"))


class Runs(unittest.TestCase):
    def run_on(self, found: dict | None, code: int = 0) -> tuple[int, int]:
        """(its exit code, how many times the sweep ran)."""
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "pictures.json"
            if found is not None:
                path.write_text(json.dumps(found))
            ran = unittest.mock.Mock(return_value=SimpleNamespace(returncode=code))
            quiet = io.StringIO()
            with (
                unittest.mock.patch.object(handover_sweep.subprocess, "run", ran),
                contextlib.redirect_stdout(quiet),
                contextlib.redirect_stderr(quiet),
            ):
                return handover_sweep.main([str(path)]), ran.call_count

    def test_what_did_not_say_what_changed_is_never_a_pass(self):
        self.assertEqual(self.run_on(None), (1, 0))
        self.assertEqual(self.run_on(shots(["04-a"], missing=["04-b"])), (1, 0))

    def test_a_red_sweep_and_one_with_no_such_test_fail(self):
        for code in (1, 79):
            self.assertEqual(self.run_on(shots(["04-a"]), code), (code, 1))

    def test_nothing_changed_runs_nothing(self):
        self.assertEqual(self.run_on(shots()), (0, 0))


if __name__ == "__main__":
    unittest.main()
