"""tool/clashes.py: which other piece a branch cannot be joined with.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import os
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
import clashes
from handover_github import Doubt


class Clashes(unittest.TestCase):
    """A repository with an origin; `other` pushes a piece, the checkout is "mine"."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "work"
        origin = Path(tmp.name) / "origin.git"
        subprocess.run(
            ["git", "init", "-q", "--bare", "-b", "main", origin], check=True
        )
        subprocess.run(["git", "init", "-q", "-b", "main", self.root], check=True)
        self.git("remote", "add", "origin", str(origin))
        self.pulls = []
        self.commit(a="1\n", b="1\n", notes="1\n")
        self.git("push", "-q", "origin", "main")

    def git(self, *arguments, at=None):
        who = {
            f"GIT_{r}_{k}": "t@t"
            for r in ("AUTHOR", "COMMITTER")
            for k in ("NAME", "EMAIL")
        }
        if at:
            who["GIT_COMMITTER_DATE"] = f"@{int(at)} +0000"
        done = subprocess.run(
            ["git", "-C", self.root, *arguments],
            check=True,
            capture_output=True,
            text=True,
            env=os.environ | who,
        )
        return done.stdout.strip()

    def commit(self, at=None, **files):
        for name, text in files.items():
            name = {"notes": "notes.md", "made": "made.g.dart", "gold": "gold.png"}.get(
                name, name
            )
            (self.root / name).write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "x", at=at)
        return self.git("rev-parse", "HEAD")

    def other(self, branch, pull=None, state="open", onto="main", at=None, **files):
        self.git("checkout", "-q", "-B", branch, onto)
        commit = self.commit(at=at, **files)
        self.git("push", "-q", "origin", branch)
        if pull:
            self.pulls.append(
                (
                    state,
                    {
                        "number": pull,
                        "head": {"sha": commit},
                        "updated_at": "2020-01-01T00:00:00Z",
                    },
                )
            )

    def mine(self, onto="main", **files):
        self.git("checkout", "-q", "-B", "mine", onto)
        self.commit(**files)

    def ask(self, path):
        return [p for state, p in self.pulls if f"state={state}&" in path]

    def said(self):
        return clashes.compare(self.root, self.ask).clashes

    def test_an_open_pull_request_and_a_pushed_branch_that_clash_are_named(self):
        self.other("theirs", pull=7, a="2\n", b="2\n")
        self.other("early", b="4\n")
        self.mine(a="3\n", b="3\n")
        self.assertEqual(
            self.said(),
            ["clashes with #7 theirs in a, b", "clashes with early in b"],
        )

    def test_nothing_is_said_when_all_can_be_joined(self):
        self.other("theirs", pull=7, a="2\n")
        self.mine(b="3\n")
        self.assertEqual(self.said(), [])

    def test_what_is_no_clash_of_two_pieces_under_way_is_left_out(self):
        long_ago = time.time() - 2 * clashes.RECENT
        cases = {
            "merged or closed": {"pull": 7, "state": "closed"},
            "pushed long ago": {"at": long_ago},
            "a release's own": {"branch": "release/7-on-abc"},
        }
        for why, how in cases.items():
            with self.subTest(why):
                self.setUp()
                self.other(**{"branch": "theirs", "a": "2\n"} | how)
                self.mine(a="3\n")
                self.assertEqual(self.said(), [])

    def test_an_old_branch_with_an_open_pull_request_counts(self):
        self.other("theirs", pull=7, at=time.time() - 2 * clashes.RECENT, a="2\n")
        self.mine(a="3\n")
        self.assertEqual(self.said(), ["clashes with #7 theirs in a"])

    def test_files_a_tool_makes_are_left_out(self):
        self.other("theirs", pull=7, made="2\n", gold="2\n", a="2\n")
        self.mine(made="3\n", gold="3\n", a="3\n")
        self.assertEqual(self.said(), ["clashes with #7 theirs in a"])

    def test_a_clash_with_main_is_no_clash_with_the_other(self):
        self.other("theirs", pull=7, a="2\n")
        self.mine(a="3\n", b="3\n")
        self.git("checkout", "-q", "main")
        self.commit(a="4\n")
        self.git("push", "-q", "origin", "main")
        self.git("checkout", "-q", "mine")
        self.assertEqual(self.said(), [], "both clash with main in `a`")
        self.other("joined", pull=8, onto="main", b="1\n1\n")
        self.git("checkout", "-q", "mine")
        self.assertEqual(
            self.said(), ["clashes with #8 joined in b"], "`a` is mine and main's"
        )

    def test_what_the_other_has_to_settle_with_main_is_its_own_trouble(self):
        self.other("theirs", pull=7, a="2\n", b="2\n")
        self.git("checkout", "-q", "main")
        self.commit(a="4\n")
        self.git("push", "-q", "origin", "main")
        self.mine(b="3\n")
        self.assertEqual(self.said(), ["clashes with #7 theirs in b"])

    def test_a_piece_whose_history_is_not_here_is_said_not_compared(self):
        self.git("checkout", "-q", "--orphan", "alone")
        self.commit(a="2\n")
        self.git("push", "-q", "origin", "alone")
        self.mine(a="3\n")
        self.assertEqual(
            clashes.compare(self.root, self.ask),
            (["not compared: alone"], {"not compared: alone": []}),
        )

    def test_this_branch_as_it_was_pushed_is_no_other_piece(self):
        self.other("mine", pull=7, a="2\n")
        self.mine(a="3\n")
        self.assertEqual(clashes.compare(self.root, self.ask), ([], {}))

    def test_past_the_newest_hundred_nothing_is_taken_for_granted(self):
        """A branch older than the oldest closed one read may be closed itself."""
        self.other("closed_before", at=time.time() - 100, a="2\n")
        self.other("theirs", pull=7, a="4\n")
        self.mine(a="3\n")
        a_minute_ago = time.gmtime(time.time() - 60)
        closed = {
            "number": 1,
            "head": {"sha": "f" * 40},
            "updated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", a_minute_ago),
        }
        both = ["clashes with #7 theirs in a", "clashes with closed_before in a"]
        self.assertEqual(self.said(), both)
        self.pulls.append(("closed", closed))
        with mock.patch.object(clashes, "ASKED", 1):
            past = "not compared: open pull requests past the newest 1"
            self.assertEqual(self.said(), [both[0], past])

    def test_a_branch_stacked_on_this_one_is_left_out(self):
        self.mine(a="3\n")
        self.other("above", pull=8, onto="mine", a="4\n")
        self.git("checkout", "-q", "mine")
        self.assertEqual(self.said(), [])

    def test_pull_requests_come_first_and_long_lists_are_cut(self):
        self.other("theirs", pull=7, **{f"f{n}": "2\n" for n in range(6)})
        self.other("early", at=time.time() + 100, a="2\n")
        self.mine(a="3\n", **{f"f{n}": "3\n" for n in range(6)})
        self.assertEqual(
            self.said(),
            [
                "clashes with #7 theirs in f0, f1, f2, f3 and 2 more",
                "clashes with early in a",
            ],
        )

    def test_a_name_with_spaces_and_accents_is_read_as_it_is(self):
        self.other("theirs", pull=7, **{"the café.md": "2\n", "gold é.png": "2\n"})
        self.mine(**{"the café.md": "3\n", "gold é.png": "3\n"})
        self.assertEqual(self.said(), ["clashes with #7 theirs in the café.md"])
        changed = clashes.compare(self.root, self.ask).changed
        self.assertEqual(changed, {"#7 theirs": ["gold é.png", "the café.md"]})

    def test_no_answer_is_never_said_to_be_no_clash(self):
        self.mine(a="3\n")

        def silent(path):
            raise Doubt("GitHub did not answer (TimeoutExpired)")

        with self.assertRaisesRegex(clashes.Silent, "did not answer"):
            clashes.compare(self.root, silent)
        self.git("remote", "set-url", "origin", "/nowhere")
        self.not_compared("git fetch: ")

    def not_compared(self, why):
        """Both answers say so."""
        lines, changed = clashes.others(self.root)
        self.assertRegex(lines[0], rf"not compared \({why}[^\n]*\)$")
        [(who, files)] = changed.items()
        self.assertRegex(who, rf"not known \({why}[^\n]*\)$")
        self.assertEqual(files, [])

    def test_a_server_that_takes_the_call_and_never_answers_ends_in_time(self):
        self.mine(a="3\n")
        with socket.create_server(("127.0.0.1", 0)) as deaf:
            port = deaf.getsockname()[1]
            self.git("remote", "set-url", "origin", f"git://127.0.0.1:{port}/x")
            with mock.patch.object(clashes, "SECONDS", 1):
                self.not_compared("it took over 1 s")
            call, _ = deaf.accept()
            with call:
                call.settimeout(5)
                while call.recv(1000):
                    pass  # closed: no git of ours is left waiting

    def test_who_else_is_in_a_file(self):
        self.other("theirs", pull=7, a="2\n", b="2\n")
        self.other("early", b="4\n")
        self.git("checkout", "-q", "main")
        self.assertEqual(
            clashes.compare(self.root, self.ask).changed,
            {"#7 theirs": ["a", "b"], "early": ["b"]},
        )


if __name__ == "__main__":
    unittest.main()
