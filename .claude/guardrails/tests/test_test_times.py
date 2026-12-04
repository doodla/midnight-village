"""tool/test_times.py: each Flutter test file's time from a json report; a red or empty run
exits red, and a bad `--top` says so in a line.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402

FILE = "/x/frontend/test/a_test.dart"


def load():
    return by_path.load(REPO / "tool" / "test_times.py")


def loading(test_id: int, suite: int = 0) -> dict:
    return {
        "type": "testStart",
        "time": 1,
        "test": {
            "id": test_id,
            "name": f"loading {FILE}",
            "suiteID": suite,
            "url": None,
        },
    }


def start(test_id: int, name: str, at: int, suite: int = 0) -> dict:
    return {
        "type": "testStart",
        "time": at,
        "test": {
            "id": test_id,
            "name": name,
            "suiteID": suite,
            "url": f"file://{FILE}",
        },
    }


def done(test_id: int, at: int, result: str = "success", hidden: bool = False) -> dict:
    return {
        "type": "testDone",
        "testID": test_id,
        "time": at,
        "result": result,
        "hidden": hidden,
    }


SUITE = {"type": "suite", "time": 0, "suite": {"id": 0, "path": FILE}}


class Run(unittest.TestCase):
    def run_tool(self, events: list[dict], *args: str) -> tuple[int, str]:
        with tempfile.TemporaryDirectory() as tmp:
            report = Path(tmp) / "report.jsonl"
            report.write_text("\n".join(json.dumps(e) for e in events) + "\n")
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                code = load().main([str(report), *args])
            return code, out.getvalue() + err.getvalue()

    def test_a_green_run_lists_its_files_and_passes(self):
        code, said = self.run_tool(
            [
                SUITE,
                loading(1),
                done(1, 900, hidden=True),
                start(2, "it", 1000),
                done(2, 2000),
            ]
        )
        self.assertEqual(code, 0, said)
        self.assertIn("1 files, 1 tests", said)

    def test_a_failing_test_named_loading_is_a_test_not_the_load(self):
        code, said = self.run_tool(
            [
                SUITE,
                loading(1),
                done(1, 900, hidden=True),
                start(2, "loading spinner shows", 1000),
                done(2, 2000, result="failure"),
            ]
        )
        self.assertEqual(code, 1)
        self.assertIn("FAILED 1", said)
        self.assertNotIn("FAILED to load", said)

    def test_a_run_where_no_test_ran_exits_red_in_a_plain_line(self):
        for events in ([], [SUITE, loading(1), done(1, 900, hidden=True)]):
            code, said = self.run_tool(events)
            self.assertEqual(code, 1, said)
            self.assertIn("no test ran", said)

    def test_top_with_no_number_says_so_and_does_not_crash(self):
        events = [SUITE, start(2, "it", 1000), done(2, 2000)]
        for args in (["--top"], ["--top", "many"]):
            code, said = self.run_tool(events, *args)
            self.assertEqual(code, 2, said)
            self.assertIn("--top takes a number", said)
        self.assertEqual(self.run_tool(events, "--top", "3")[0], 0)


if __name__ == "__main__":
    unittest.main()
