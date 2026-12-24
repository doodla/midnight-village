"""tool/test_parts.py: every Flutter test file is in exactly one of GitHub's parts, and a
part is red when a file it was given did not run.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import re
import subprocess
import sys
import tempfile
import unittest
from collections import Counter
from itertools import chain
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402


def load():
    return by_path.load(REPO / "tool" / "test_parts.py")


def report(*files: tuple[int, str, bool, int]) -> str:
    """A run's json report: (suite, file, whether it loaded, its tests that ended)."""
    events = []
    for suite, file, loaded, tests in files:
        path = str(REPO / "frontend" / file)
        first = suite * 100
        events += [
            {"type": "suite", "suite": {"id": suite, "path": path}},
            {
                "type": "testStart",
                "time": 1,
                "test": {
                    "id": first,
                    "name": f"loading {path}",
                    "suiteID": suite,
                    "url": None,
                },
            },
            {
                "type": "testDone",
                "testID": first,
                "time": 2,
                "result": "success" if loaded else "error",
                "hidden": loaded,
            },
        ]
        for n in range(1, tests + 1):
            test = {"id": first + n, "name": f"t{n}", "suiteID": suite, "url": "x"}
            events += [
                {"type": "testStart", "time": 3, "test": test},
                {
                    "type": "testDone",
                    "testID": first + n,
                    "time": 4,
                    "result": "success",
                    "hidden": False,
                },
            ]
    return "\n".join(map(json.dumps, events))


class EveryFileIsInOnePart(unittest.TestCase):
    def test_the_parts_github_runs_hold_every_test_file_once(self):
        workflow = (REPO / ".github/workflows/flutter-tests.yml").read_text()
        (of,) = set(
            re.findall(r"just test-widgets \$\{\{ matrix\.part \}\} (\d+)", workflow)
        )
        given = Counter()
        for part in range(1, int(of) + 1):
            out = subprocess.run(
                [
                    sys.executable,
                    str(REPO / "tool/test_parts.py"),
                    "files",
                    str(part),
                    of,
                ],
                capture_output=True,
                text=True,
                check=True,
            ).stdout.split()
            self.assertTrue(out, f"part {part} of {of} has no file")
            given.update(out)
        # git's own list, not the tool's walk of the folder
        tracked = subprocess.run(
            ["git", "-C", str(REPO), "ls-files", "--", "frontend/test/*_test.dart"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.split()
        self.assertGreater(len(tracked), 200)
        # the golden job runs every file's golden tests; a file of nothing else is its alone
        golden = subprocess.run(
            [
                *("git", "-C", str(REPO), "grep", "-l", r"^@Tags(\['golden'\])$"),
                *("--", "frontend/test/*_test.dart"),
            ],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.split()
        just = (REPO / "frontend/justfile").read_text()
        recipe = just.split("\nflutter-test-golden:\n")[1].split("\n\n")[0]
        self.assertIn(" --tags golden --file-reporter ", recipe)
        for file in tracked:
            times = 0 if file in golden else 1
            self.assertEqual(given[file.removeprefix("frontend/")], times, file)
        self.assertEqual(set(given.values()), {1})

    def test_a_file_no_time_is_known_for_is_dealt_and_a_long_one_goes_first(self):
        files = [f"test/{n}_test.dart" for n in range(40)]
        parts = load().deal(files, {"test/7_test.dart": 500.0}, 3)
        self.assertEqual(sorted(chain(*parts)), sorted(files))
        (longest,) = [p for p in parts if "test/7_test.dart" in p]
        self.assertEqual(longest[0], "test/7_test.dart")
        self.assertLess(len(longest), 20)


class APartIsRedWhenAFileDidNotRun(unittest.TestCase):
    A, B = "test/widget_test.dart", "test/font_licences_test.dart"

    def left(self, *files, among=None) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "report.jsonl"
            path.write_text(report(*files))
            return load().unreported(among or [self.A, self.B], path)

    def test_every_file_that_ran_is_fine(self):
        self.assertEqual(self.left((1, self.A, True, 2), (2, self.B, True, 1)), [])

    def test_a_file_that_is_missing_failed_to_load_or_ran_nothing_is_named(self):
        self.assertEqual(self.left((1, self.A, True, 2)), [self.B])
        self.assertEqual(
            self.left((1, self.A, True, 2), (2, self.B, False, 0)), [self.B]
        )
        self.assertEqual(
            self.left((1, self.A, True, 2), (2, self.B, True, 0)), [self.B]
        )

    def test_a_golden_file_may_leave_its_tests_to_the_golden_job_but_must_load(self):
        file = "test/design_system/skin/component_sheet_golden_test.dart"
        self.assertEqual(self.left((1, file, True, 0), among=[file]), [])
        self.assertEqual(self.left((1, self.A, True, 1), among=[file]), [file])


if __name__ == "__main__":
    unittest.main()
