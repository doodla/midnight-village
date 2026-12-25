"""`just phones` without a browser (tool/phones/phones.py): what a run is named, which commit
it plays, its ports, which run a command is for, and that a run stops only what is its own.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import re
import socket
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import by_path  # noqa: E402

phones = by_path.load(ROOT / "tool" / "phones" / "phones.py")


class Phones(unittest.TestCase):
    def setUp(self):
        temp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(mock.patch.multiple(phones, TEMP=temp, RUNS=temp / "runs"))
        self.drop = self.enterContext(
            mock.patch.object(phones, "drop", return_value="")
        )
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def run_of(self, name, ready=True):
        """A run with one process that carries its mark, as one that is up."""
        process = subprocess.Popen(["sleep", "60"], env=phones.env_of(f"phones-{name}"))
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        state = {"mark": f"phones-{name}", "pids": [process.pid], "ready": ready}
        phones.whole(phones.RUNS / name / "state.json", json.dumps(state))
        return process

    def test_a_run_is_named_after_its_branch_and_fits_a_database_name(self):
        given = ("claude/New-End.2", "main", "0123456789abcdef", "a/" + "x" * 90)
        names = [phones.name_of(ref) for ref in given]
        self.assertEqual(names, ["new_end_2", "main", "012345678", "x" * 24])
        self.assertLess(len(phones.DATABASE + "x" * 24), 64)

    def test_what_is_no_branch_is_refused_before_anything_is_made(self):
        for ref in ("--force", "a b", "x;y", "../x", ""):
            with self.assertRaises(phones.Refused):
                phones.name_of(ref)
        with mock.patch.object(phones, "git", return_value=""):
            with self.assertRaisesRegex(phones.Refused, "no branch or commit 'gone'"):
                phones.up("gone")
        self.assertFalse(phones.RUNS.exists())

    def test_a_commit_keeps_its_ports_and_steps_past_ones_in_use(self):
        sha = "00000001" * 5
        with mock.patch.object(phones, "free", return_value=True):
            first = phones.ports_for(sha, set())
            self.assertEqual(first, phones.ports_for(sha, set()))
            self.assertFalse(set(first) & set(phones.ports_for(sha, {first[1]})))
        with socket.create_server(("127.0.0.1", 0)) as s:
            self.assertFalse(phones.free(s.getsockname()[1]))

    def test_a_command_goes_to_the_run_it_names_or_this_checkouts_only_one(self):
        runs = {"main": {"from": "me"}, "end": {"from": "me"}, "x": {"from": "you"}}
        self.assertEqual(phones.pick(["see", "A"], runs, "me"), ("end", ["see", "A"]))
        self.assertEqual(phones.pick(["main", "see"], runs, "me"), ("main", ["see"]))
        with self.assertRaisesRegex(phones.Refused, "say which run"):
            phones.pick(["see"], runs, "nobody")

    def test_no_command_of_the_phones_is_hidden_by_up_or_down(self):
        text = (ROOT / "tool" / "phones" / "phones.cjs").read_text()
        commands = set(re.findall(r"^  async (\w+)\(", text, re.MULTILINE))
        self.assertLessEqual({"see", "tap"}, commands)
        self.assertFalse({"up", "down"} & commands)

    def test_the_server_gets_this_machines_database_and_not_the_jobs_mark(self):
        given = {"DB_NAME": "live", "DB_HOST": "far", "JOB_RUN": "j", "HEAVY_JOB": "j"}
        given |= {"PGHOSTADDR": "203.0.113.9", "PHONE_FRAMES_BUILD": "js"}
        with mock.patch.dict(phones.os.environ, given):
            env = phones.env_of("phones-x")
        self.assertEqual((env["DB_HOST"], env["JOB_RUN"]), ("localhost", "phones-x"))
        self.assertFalse(
            {"DB_NAME", "HEAVY_JOB", "PGHOSTADDR", "PHONE_FRAMES_BUILD"} & env.keys()
        )

    def test_down_stops_the_runs_own_processes_and_no_others(self):
        mine, theirs = self.run_of("mine"), self.run_of("theirs")
        self.assertEqual([s["is"] for s in phones.known().values()], ["up", "up"])
        phones.down(["mine"])
        self.assertIsNotNone(mine.wait(5))
        self.assertIsNone(theirs.poll())
        self.drop.assert_called_once_with("mine")
        self.assertEqual(list(phones.known()), ["theirs"])

    def test_the_next_up_cleans_a_run_that_died_or_never_was_ready(self):
        gone, half = self.run_of("gone"), self.run_of("half", ready=False)
        gone.kill()
        gone.wait()
        refused = mock.patch.object(phones, "ports_for", side_effect=phones.Refused)
        with mock.patch.object(phones, "commit_of", return_value="a" * 40), refused:
            with self.assertRaises(phones.Refused):
                phones.up("new")
        self.assertIsNotNone(half.wait(5))
        self.assertEqual(phones.known(), {})

    def test_a_database_that_stays_is_said_and_the_run_kept_for_the_next_try(self):
        self.run_of("mine")
        self.drop.return_value = "no Postgres"
        with self.assertRaisesRegex(phones.Refused, "its database stays: no Postgres"):
            phones.down(["mine"])
        self.assertIn("mine", phones.known())


if __name__ == "__main__":
    unittest.main()
