"""Exercise speed-verdict's file handling and retries without a browser or build."""

import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool" / "phone_frames"))
import speed_verdict as speed

VOTE = "g1 Drunk: 09 Vote for"


class SpeedRuns(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)
        self.args = [
            "HEAD",
            "HEAD",
            "--runs",
            "2",
            "--moments",
            VOTE,
            "--out",
            tmp.name,
        ]

    def test_prior_outputs_refused_before_building_or_overwriting(self):
        for name in ("head.map.json", "base2.json", "head13.raw.json", "verdict.md"):
            prior = self.out / name
            prior.write_text("old")
            with (
                self.subTest(name=name),
                mock.patch.dict(os.environ, HEAVY_SLOT="1"),
                mock.patch.object(speed, "commit", side_effect=AssertionError),
                contextlib.redirect_stderr(io.StringIO()) as err,
            ):
                self.assertEqual(speed.main(self.args), 2)
                self.assertIn(name, err.getvalue())
                self.assertEqual(prior.read_text(), "old")
            prior.unlink()

    def test_legacy_and_pre_loss_rows_survive_but_unavailable_rows_do_not(self):
        log = self.out / "head1.log"
        log.write_text("bad run")
        row = {"name": VOTE, "tap": {"first_ms": 54}}
        old = {"rows": [row]}
        self.assertIsNone(speed.failure(0, old, log))
        for code, extra in (
            (0, {"gave_up": ["late"]}),
            (0, {"rows": [{**row, "gave_up": True}]}),
            (0, {"summary": None}),
            (0, {"summary_unavailable": "missing content"}),
            (2, {}),
            (3, {}),
        ):
            with self.subTest(code=code, extra=extra):
                self.assertTrue(speed.failure(code, {**old, **extra}, log))
        lost = dict(
            old,
            lost={"at": "later"},
            summary=None,
            summary_unavailable="a step was lost",
        )
        self.assertIsNone(speed.failure(3, lost, log))
        self.assertEqual(
            speed.values(lost, [{"name": VOTE, "kind": "tap"}]), {VOTE: 54}
        )

    def test_zero_first_change_is_valid_and_old_files_can_use_steps(self):
        rows = [
            {"name": "now", "first_change_ms": 0},
            {"name": "old", "steps": [[36, 1]]},
        ]
        chosen = [{"kind": "event", "name": row["name"]} for row in rows]
        self.assertEqual(speed.values({"rows": rows}, chosen), {"now": 0, "old": 36})

    def test_incomplete_runs_retried_and_vote_feedback_distinguished_from_answer(self):
        def run(cmd, **kwargs):
            if "--map-only" in cmd:
                Path(cmd[cmd.index("--boxes") + 1]).write_text("{}")
                return subprocess.CompletedProcess(cmd, 0)
            dest = Path(cmd[cmd.index("--out") + 1])
            base = dest.stem.startswith("base")
            tap = {"first_ms": 300 if base else 80, "answer_ms": 450 if base else 900}
            result = {"rows": [{"name": VOTE, "tap": tap}], "summary": {"moments": 1}}
            if dest.stem == "head1":
                result.update(summary=None, summary_unavailable="missing content")
            speed.write(dest, result)
            return subprocess.CompletedProcess(cmd, 2 if dest.stem == "base1" else 0)

        (self.out / "base1.notes.json").touch()
        with (
            mock.patch.dict(os.environ, HEAVY_SLOT="1"),
            mock.patch.object(speed, "commit", return_value="same"),
            mock.patch.object(speed, "checkout", return_value=self.out),
            mock.patch.object(speed, "port_for", return_value=0),
            mock.patch.object(subprocess, "run", run),
            contextlib.redirect_stdout(io.StringIO()) as stdout,
            contextlib.redirect_stderr(io.StringIO()),
        ):
            self.assertEqual(speed.main(self.args), 0)
        result = json.loads((self.out / "verdict.json").read_text())
        for runs in result["runs"].values():
            self.assertEqual(len(runs), 3)
            self.assertTrue(runs[0]["failed"])
            self.assertEqual(runs[0]["values"], {})
        self.assertEqual(result["rows"][0]["metric"], "tap.first_ms")
        self.assertEqual(result["rows"][0]["gap_ms"], -220)
        self.assertIn("first control feedback", result["sentence"])
        for output in (
            stdout.getvalue(),
            (self.out / "verdict.md").read_text(),
            result["scope"],
        ):
            self.assertIn("tap.answer_ms", output)
            self.assertIn("bar.py", output)
