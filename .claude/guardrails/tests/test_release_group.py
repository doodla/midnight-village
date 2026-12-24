"""Groups (tool/release_group.py): two to four approved changes joined, checked once, then
merged in the same order so that main ends as exactly the tree that was checked. What may
not be in a group is refused by the tool, and merging refuses whatever moved since.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import live_proof
import release_group
from release_repo import NAME, ReleaseRepo, promote_live


class Groups(ReleaseRepo):
    def setUp(self):
        super().setUp()
        for name, value in (("github", self.github), ("sleep", lambda s: None)):
            self.addCleanup(setattr, release_group, name, getattr(release_group, name))
            setattr(release_group, name, value)
        self.said: list[str] = []

    def branches(self) -> dict[str, str]:
        lines = self.sh("ls-remote", "origin", "refs/heads/release/*").splitlines()
        return {ref.removeprefix("refs/heads/"): c for c, ref in map(str.split, lines)}

    def refuses(self, says: str, *numbers: str, step=release_group.start) -> None:
        main = self.main()
        with self.assertRaises((release_group.Refused, live_proof.Doubt)) as raised:
            step(list(numbers), say=self.said.append)
        self.assertIn(says, str(raised.exception))
        self.assertEqual(self.main(), main, "a refusal merged something")

    def two(self) -> str:
        """#1 and #2 joined and green; the branch."""
        base = self.main()
        self.pull(1, {"backend/apps/a.py": "2\n"}, on=base)
        self.pull(2, {"frontend/lib/a.dart": "2\n"}, on=base)
        release_group.start(["1", "2"], say=self.said.append)
        ((branch, tip),) = self.branches().items()
        self.github.check(tip, "push", branch)
        return branch

    def test_a_group_is_checked_once_merged_in_order_and_proved(self):
        branch = self.two()
        tip = self.branches()[branch]
        release_group.finish(["1", "2"], say=self.said.append)
        main = self.main()
        self.sh("fetch", "-q", "origin")
        self.assertEqual(release_group.tree(main), release_group.tree(tip))
        subjects = self.sh("log", "--format=%s", f"{self.first}..{main}").splitlines()
        self.assertEqual(subjects, ["feat: change 2 (#2)", "feat: change 1 (#1)"])
        proof = live_proof.Proof(promote_live.git, self.github, NAME, self.required)
        how = proof.prove(main, self.first, self.first, self.first)
        self.assertIn(branch, how)

    def test_one_five_or_the_same_twice_is_no_group(self):
        self.refuses("two to 4", "1")
        self.refuses("two to 4", "1", "2", "3", "4", "5")
        self.refuses("two to 4", "1", "1")

    def test_a_migration_or_what_checks_the_game_is_never_in_a_group(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        self.pull(2, {"backend/apps/core/migrations/0099_x.py": "1\n"})
        self.pull(3, {"tool/x.py": "1\n"})
        self.refuses("has a migration", "1", "2")
        self.refuses("goes alone", "3", "1")
        self.assertEqual(self.branches(), {})

    def test_what_is_not_ready_or_not_green_is_never_in_a_group(self):
        self.pull(1, {"backend/apps/a.py": "2\n"})
        other = self.pull(2, {"backend/apps/b.py": "2\n"}, checked=False)
        self.refuses("has no run", "1", "2")
        runs = self.github.check(other["head"]["sha"], "pull_request", "b2")
        runs[1]["conclusion"] = "failure"
        self.refuses("ended failure", "1", "2")
        runs[1]["conclusion"] = "success"
        for field, value in (
            ("draft", True),
            ("state", "closed"),
            ("base", {"ref": "spec/x"}),
        ):
            with self.subTest(field):
                kept, other[field] = other[field], value
                self.refuses("not an open, ready", "1", "2")
                other[field] = kept

    def test_two_that_clash_are_refused_by_name(self):
        base = self.main()
        self.pull(1, {"backend/apps/a.py": "2\n"}, on=base)
        self.pull(2, {"backend/apps/a.py": "3\n"}, on=base)
        self.refuses("#2 does not merge cleanly", "1", "2")

    def test_merging_refuses_until_the_joined_branch_is_green(self):
        self.two()
        run = self.github.runs[-2]
        run.update(status="in_progress", conclusion=None)
        self.refuses("still running", "1", "2", step=release_group.finish)
        run.update(status="completed", conclusion="failure")
        self.refuses("ended failure", "1", "2", step=release_group.finish)

    def test_merging_refuses_what_moved_since_it_was_checked(self):
        self.two()
        self.refuses("Join them again", "2", "1", step=release_group.finish)
        pull = self.github.pulls[1]
        kept = dict(pull["head"])
        self.pull(
            2,
            {"frontend/lib/a.dart": "2\n", "frontend/lib/b.dart": "1\n"},
            on=self.first,
        )
        self.github.pulls.pop(1)
        self.refuses("changed after it was joined", "1", "2", step=release_group.finish)
        self.github.pulls[-1]["head"] = kept
        self.squash(self.pull(3, {"docs/x.md": "1\n"}))
        self.refuses("main moved", "1", "2", step=release_group.finish)

    def test_merging_refuses_on_a_red_main_or_one_that_has_not_caught_up(self):
        self.two()
        checks = [r for r in self.github.runs if r["head_sha"] == self.first]
        checks[1]["conclusion"] = "failure"
        self.refuses("main is red", "1", "2", step=release_group.finish)
        checks[1]["conclusion"] = "cancelled"
        with self.assertRaises(live_proof.Doubt):
            release_group.finish(["1", "2"], say=self.said.append)
        self.assertEqual(self.main(), self.first)

    def test_a_merge_that_slips_in_between_stops_the_rest(self):
        self.two()
        other = self.pull(3, {"docs/x.md": "1\n"})
        squash = self.squash

        def slips(pull):
            if pull["number"] == 1:
                squash(other)
            return squash(pull)

        self.squash = slips
        with self.assertRaises(release_group.Refused) as raised:
            release_group.finish(["1", "2"], say=self.said.append)
        self.assertIn("not merged: #2", str(raised.exception))
        self.assertEqual(self.github.pulls[1]["state"], "open")


if __name__ == "__main__":
    unittest.main()
