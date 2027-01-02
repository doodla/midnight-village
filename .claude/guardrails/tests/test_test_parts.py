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


class ACutFileLosesNothing(unittest.TestCase):
    """`X_run.dart` deals its cases over its count of parts, and each part is run by the
    file `X_<part>of<count>_test.dart`: a count with no file for a part would leave a
    share of the cases to nobody, with every check green."""

    NAME = re.compile(r"(.+)_(\d+)of(\d+)_test\.dart")
    COUNT = re.compile(r"^const (?:int )?\w+(?:Parts|Shards) = (\d+);$", re.M)
    MAIN = re.compile(r"^void main\(\) => (run\w+)\((\d+)\);$", re.M)

    def wrong(self, files: dict[str, str]) -> list[str]:
        """What is wrong with these cut files ({path: text}, each `_run.dart` too)."""
        parts: dict[str, dict[int, tuple[int, str]]] = {}
        found = []
        for path, text in files.items():
            if name := self.NAME.fullmatch(path):
                cut, part, of = name[1], int(name[2]), int(name[3])
                if part in parts.setdefault(cut, {}):
                    found.append(f"{path}: part {part} has two files")
                parts[cut][part] = of, text
        for path, text in files.items():  # a count whose files are all gone
            if path.endswith("_run.dart") and self.COUNT.search(text):
                parts.setdefault(path.removesuffix("_run.dart"), {})
        for cut, mine in parts.items():
            cases = files.get(f"{cut}_run.dart", "")
            counts = self.COUNT.findall(cases)
            if len(counts) != 1:
                found.append(f"{cut}_run.dart: no one `const ...Parts = <n>;`")
                continue
            count = int(counts[0])
            if sorted(mine) != list(range(1, count + 1)):
                found.append(f"{cut}: {count} parts, files for {sorted(mine)}")
            for part, (of, text) in sorted(mine.items()):
                calls = self.MAIN.findall(text)
                own = (
                    f"import '{Path(cut).name}_run.dart';" in text
                    and len(calls) == 1
                    and f"\nvoid {calls[0][0]}(" in f"\n{cases}"
                )
                if not own or of != count or int(calls[0][1]) != part:
                    found.append(
                        f"{cut}_{part}of{of}: does not run part {part}/{count}"
                    )
        return found

    def test_every_part_of_every_cut_file_is_run_by_its_own_file(self):
        out = subprocess.run(
            ["git", "-C", str(REPO), "ls-files", "--", "frontend/*.dart"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.split()
        files = {
            f: (REPO / f).read_text()
            for f in out
            if self.NAME.fullmatch(f) or f.endswith("_run.dart")
        }
        self.assertGreater(len(files), 20)
        self.assertEqual(self.wrong(files), [])

    def test_a_part_with_no_file_two_files_or_another_parts_is_named(self):
        cases = "void runA(int part) {}\n"
        part = "import '{}_run.dart';\n\nvoid main() => run{}({});\n"
        good = {
            "t/a_run.dart": f"const aParts = 2;\n{cases}",
            "t/a_1of2_test.dart": part.format("a", "A", 1),
            "t/a_2of2_test.dart": part.format("a", "A", 2),
        }
        self.assertEqual(self.wrong(good), [])
        for what, change in {
            "one more part": {"t/a_run.dart": f"const aParts = 3;\n{cases}"},
            "another part": {"t/a_2of2_test.dart": part.format("a", "A", 1)},
            "another test's part": {"t/a_2of2_test.dart": part.format("b", "B", 2)},
            "no count": {"t/a_run.dart": cases},
            "a part of three": {"t/a_2of3_test.dart": part.format("a", "A", 2)},
            "a test with no files": {"t/b_run.dart": "const bParts = 1;\n"},
        }.items():
            with self.subTest(what):
                self.assertNotEqual(self.wrong(good | change), [])
        del good["t/a_2of2_test.dart"]
        self.assertNotEqual(self.wrong(good), [])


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


class TheTimesAreReadFromTheLogs(unittest.TestCase):
    """GitHub keeps no report, so a part's log says its slow files' seconds."""

    STAMP = "2027-01-02T12:00:00.0000000Z "

    def setUp(self):
        self.parts = load()
        self.logs = [
            f"{self.STAMP}{self.parts.ran_line(part, 2, 9, slow)}\n"
            for part, slow in ((1, {"test/a_test.dart": 40}), (2, {}))
        ]

    def test_every_parts_slow_files_are_gathered_longest_first(self):
        self.logs[1] = self.parts.ran_line(2, 2, 9, {"test/b_test.dart": 99})
        found = self.parts.slow_files(self.logs)
        self.assertEqual(
            list(found.items()), [("test/b_test.dart", 99), ("test/a_test.dart", 40)]
        )

    def test_a_run_with_a_part_missing_or_red_is_refused(self):
        self.assertEqual(self.parts.slow_files(self.logs), {"test/a_test.dart": 40})
        for logs in (self.logs[:1], [self.logs[0], "red\n"], [self.logs[0]] * 2, []):
            with self.subTest(logs), self.assertRaises(SystemExit):
                self.parts.slow_files(logs)


if __name__ == "__main__":
    unittest.main()
