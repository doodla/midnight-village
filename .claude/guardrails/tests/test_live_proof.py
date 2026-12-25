"""The short way (tool/live_proof.py): a merge goes live without main repeating its checks
only when they are proved to have passed on exactly its tree. Each condition has a
deliberate break here, and every break must end in a doubt: then main's checks are waited
for, as always.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import github_checks
import live_proof
from release_repo import FILES, NAME, ReleaseRepo, promote_live, with_draft_names


class TheShortWay(ReleaseRepo):
    def setUp(self):
        super().setUp()
        self.floor = self.first
        self.api: live_proof.Api = self.github

    def ask(self, commit: str) -> str:
        self.checkout(commit)
        proof = live_proof.Proof(promote_live.git, self.api, NAME, self.required)
        return proof.prove(
            commit,
            promote_live.remote_head("live-server"),
            promote_live.remote_head("live-app"),
            self.floor,
        )

    def doubt(self, commit: str, says: str, kind=live_proof.Doubt) -> None:
        with self.assertRaises(kind) as raised:
            self.ask(commit)
        self.assertIn(says, str(raised.exception))

    def one(self, files=None) -> tuple[dict, str]:
        pull = self.pull(1, files or {"backend/apps/a.py": "2\n"})
        return pull, self.squash(pull)

    def runs(self, commit: str) -> list[dict]:
        return [r for r in self.github.runs if r["head_sha"] == commit]

    def test_a_merge_whose_tree_its_pull_request_was_checked_on_is_proved(self):
        _, merge = self.one()
        self.assertIn("#1's own checks", self.ask(merge))

    # ---- 1. the same tree ----

    def test_a_pull_request_that_lacked_part_of_main_is_not_proof(self):
        old = self.main()
        self.squash(self.pull(2, {"frontend/lib/b.dart": "1\n"}))
        merge = self.squash(self.pull(1, {"backend/apps/a.py": "2\n"}, on=old))
        self.doubt(merge, "checked without all of main")

    def test_a_merge_that_is_not_the_checked_tree_is_not_proof(self):
        pull = self.pull(1, {"backend/apps/a.py": "2\n"})
        self.sh("switch", "-q", "--detach", "origin/main")
        self.write({"backend/apps/a.py": "something else\n"})
        merge = self.commit("feat: change 1 (#1)")
        self.sh("push", "-q", "origin", "HEAD:main")
        pull.update(state="closed", merged_at="now", merge_commit_sha=merge)
        self.doubt(merge, "not the merged tree")

    def test_a_pull_request_that_once_had_another_base_is_not_proof(self):
        for event in ("base_ref_changed", "automatic_base_change_succeeded"):
            with self.subTest(event):
                if not self.github.events:
                    _, self.merge = self.one()
                self.github.events[1] = [{"event": event}]
                self.doubt(self.merge, "another base")

    def test_a_pull_request_into_another_branch_is_not_proof(self):
        pull, merge = self.one()
        pull["base"] = {"ref": "spec/x"}
        self.doubt(merge, "not aimed at main")

    def test_a_head_with_a_second_pull_request_is_not_proof(self):
        pull, merge = self.one()
        other = {
            **pull,
            "number": 9,
            "base": {"ref": "spec/x"},
            "merge_commit_sha": "x",
        }
        self.github.pulls.append(other)
        self.doubt(merge, "heads more than #1")

    # ---- 2. every required check, by our own runs, at the first attempt ----

    def required_of(self, run: int) -> list[dict]:
        return [j for j in self.github.jobs[run] if j["name"] in self.required]

    def test_no_check_may_be_anything_but_a_success(self):
        pull, merge = self.one()
        runs = {r["path"]: r["id"] for r in self.runs(pull["head"]["sha"])}
        for path in FILES:
            for job in self.required_of(runs[path]):
                for ended in ("failure", "skipped", "neutral", "cancelled", None):
                    with self.subTest(job["name"], ended=ended):
                        job["conclusion"] = ended
                        self.doubt(merge, job["name"])
                        job["conclusion"] = "success"
        self.ask(merge)

    def test_a_check_that_never_ran_is_not_proof(self):
        pull, merge = self.one()
        for run in self.runs(pull["head"]["sha"]):
            for job in self.required_of(run["id"]):
                self.github.jobs[run["id"]].remove(job)
                self.doubt(merge, job["name"])
                self.github.jobs[run["id"]].append(job)

    def test_only_this_repositorys_own_first_finished_runs_count(self):
        pull, merge = self.one()
        for change, says in (
            ({"run_attempt": 2}, "second attempt"),
            ({"conclusion": "failure"}, "ended failure"),
            ({"status": "in_progress", "conclusion": None}, "still running"),
            ({"path": ".github/workflows/mine.yml"}, "has no run"),
            ({"head_repository": {"full_name": "x/fork"}}, "has no run"),
            ({"event": "workflow_dispatch"}, "has no run"),
            ({"repository": {"full_name": "x/fork"}}, "has no run"),
            ({"head_repository": None}, "no head_repository"),
            ({"head_branch": "other"}, "has no run"),
        ):
            for run in self.runs(pull["head"]["sha"])[:2]:
                with self.subTest(change, path=run["path"]):
                    kept = dict(run)
                    run.update(change)
                    self.doubt(merge, says)
                    run.clear()
                    run.update(kept)
        self.ask(merge)

    def test_a_failed_run_beside_a_green_one_is_a_doubt(self):
        pull, merge = self.one()
        head = pull["head"]["sha"]
        failed = self.github.check(head, "pull_request", "b1")[0]
        failed["conclusion"] = "failure"
        self.doubt(merge, "ended failure")

    def test_a_drafts_run_beside_the_full_one_denies_nothing(self):
        self.write_draft_names()
        pull = self.pull(1, {"backend/apps/a.py": "2\n"}, checked=False)
        head = pull["head"]["sha"]
        self.github.draft_round(head, "b1")
        drafts = self.github.draft_round(head, "b1")  # stopped as it was marked ready
        drafts[0]["conclusion"] = "cancelled"
        self.github.check(head, "pull_request", "b1")
        merge = self.squash(pull)
        self.assertIn("#1's own checks", self.ask(merge))

    def test_a_drafts_run_alone_proves_nothing(self):
        self.write_draft_names()
        pull = self.pull(1, {"backend/apps/a.py": "2\n"}, checked=False)
        self.github.draft_round(pull["head"]["sha"], "b1")
        merge = self.squash(pull)
        self.doubt(merge, "ran only a draft's fast checks")
        proof = live_proof.Proof(promote_live.git, self.api, NAME, self.required)
        with self.assertRaisesRegex(live_proof.Doubt, "mark it ready"):
            proof.green(pull["head"]["sha"], "pull_request", "b1", first_try=False)

    def test_a_red_run_that_may_have_been_full_is_no_drafts(self):
        self.write_draft_names()
        pull = self.pull(1, {"backend/apps/a.py": "2\n"}, checked=False)
        head = pull["head"]["sha"]
        red = self.github.draft_round(head, "b1")[0]
        self.github.check(head, "pull_request", "b1")
        merge = self.squash(pull)
        self.ask(merge)
        run, jobs = dict(red), json.dumps(self.github.jobs[red["id"]])

        def of(name: str) -> dict:
            return next(j for j in self.github.jobs[red["id"]] if name in j["name"])

        for change in (
            lambda: of("Backend tests").update(conclusion="failure"),
            lambda: of("Backend tests").update(conclusion="cancelled"),
            lambda: of("Backend tests").update(name="Backend tests"),
            lambda: of("privacy").update(conclusion="failure"),
            lambda: of("lint").update(conclusion="timed_out"),
            lambda: of("Backend Checks")["steps"][0].update(conclusion="skipped"),
            lambda: of("Backend Checks").pop("steps"),
            lambda: red.update(run_attempt=2),
        ):
            change()
            self.doubt(merge, "ended failure")
            red.update(run)
            self.github.jobs[red["id"]] = json.loads(jobs)
        self.ask(merge)

    def write_draft_names(self) -> str:
        """Main's workflow files name the jobs a draft leaves out as such, checked and live;
        files that do already stay as they are."""
        for path in FILES:
            text = (self.root / path).read_text()
            self.write({path: with_draft_names(path, text)})
        if not self.sh("status", "--porcelain"):
            return self.main()
        commit = self.commit("chore: name what a draft leaves out")
        self.sh("push", "-q", "origin", "HEAD:main")
        self.github.check(commit, "push", "main")
        self.github.live_check(commit)
        self.go_live(commit)
        return commit

    def test_old_and_new_commits_name_the_same_required_checks(self):
        proof = live_proof.Proof(promote_live.git, self.api, NAME, self.required)
        new = self.write_draft_names()
        for path in FILES:
            text = (self.root / path).read_text()
            text = text.replace(github_checks.NOT_ON_A_DRAFT, "")
            self.write({path: text})
        old = self.commit("chore: as it was")
        self.sh("push", "-q", "origin", "HEAD:main")
        self.checkout()
        self.assertEqual(proof.workflows(old), proof.workflows(new))
        self.assertEqual(proof.workflows(old), self.names)

    def test_every_required_check_is_the_job_of_one_workflow(self):
        self.required.append("A check no workflow has")
        _, merge = self.one()
        self.doubt(merge, "exactly one workflow")

    def test_a_description_edited_at_once_counts_by_its_last_reading(self):
        pull, merge = self.one()
        head = pull["head"]["sha"]
        first = next(r for r in self.runs(head) if r["path"] == FILES[2])
        late = self.github.check(head, "pull_request", "b1")
        for run in late[:2]:
            self.github.runs.remove(run)
        for ended in ("cancelled", "failure"):
            first["conclusion"] = ended
            self.ask(merge)
        late[2]["conclusion"] = "cancelled"
        self.doubt(merge, "PR description")
        late[2]["conclusion"] = "success"
        next(r for r in self.runs(head) if r["path"] == FILES[1])["conclusion"] = (
            "cancelled"
        )
        self.github.check(head, "pull_request", "b1")
        self.doubt(merge, "ended cancelled")

    def test_a_run_of_another_commit_or_an_older_green_one_does_not_count(self):
        pull, merge = self.one()
        head = pull["head"]["sha"]
        runs = [r for r in self.runs(head) if r["path"] == FILES[1]]
        ask = self.github
        self.api = lambda path: (
            {"workflow_runs": [{**r, "head_sha": "0" * 40} for r in self.runs(head)]}
            if path.startswith(f"actions/runs?head_sha={head}")
            else ask(path)
        )
        self.doubt(merge, "has no run")
        self.api = ask
        late = self.github.check(head, "pull_request", "b1")[1]
        self.github.jobs[late["id"]][0]["conclusion"] = "failure"  # the newest decides
        self.assertEqual(runs[0]["conclusion"], "success")
        self.doubt(merge, "failure")

    def test_the_live_branches_must_be_there_on_one_line_and_recent(self):
        _, merge = self.one()
        side = self.sh(
            "commit-tree", "-m", "aside", "-p", self.first, f"{merge}^{{tree}}"
        )
        proof = live_proof.Proof(promote_live.git, self.api, NAME, self.required)
        self.github.live_check(side)
        self.checkout(merge)
        with self.assertRaisesRegex(live_proof.Doubt, "not on one line"):
            proof.prove(merge, self.first, side, self.floor)  # a commit not here
        self.sh("push", "-q", "origin", f"{side}:refs/heads/aside")
        self.checkout(merge)
        for server, app, says in (
            ("", self.first, "does not exist"),
            (self.first, "", "does not exist"),
            (merge, side, "not on one line"),
            (side, side, "not among main's last"),
        ):
            with self.subTest(says), self.assertRaises(live_proof.Doubt) as raised:
                proof.prove(merge, server, app, self.floor)
            self.assertIn(says, str(raised.exception))

    def test_every_carried_change_needs_its_own_pull_request_and_description(self):
        early = self.pull(5, {"docs/x.md": "1\n"})
        between = self.squash(early)
        _, merge = self.one()
        self.ask(merge)
        (run,) = [r for r in self.runs(early["head"]["sha"]) if r["path"] == FILES[2]]
        run["conclusion"] = "failure"
        self.doubt(merge, "did not pass on #5")
        run["conclusion"] = "success"
        ask = self.github
        stray = {**early, "merge_commit_sha": "0" * 40}
        self.api = lambda path: (
            [stray] if path.startswith(f"commits/{between}/") else ask(path)
        )
        self.doubt(merge, "not the merge of exactly one")

    def test_main_passes_by_its_own_pushes_a_re_run_included(self):
        _, merge = self.one()
        mine = next(r for r in self.runs(self.first) if r["path"] == FILES[0])
        mine["run_attempt"] = 2
        self.ask(merge)
        old = self.github.check("0" * 40, "push", "main")[0]
        old["conclusion"] = "failure"
        self.github.check("0" * 40, "workflow_dispatch", "main")
        self.doubt(merge, "main is red")

    # ---- 3. main is not red, and has caught up ----

    def test_a_red_main_closes_the_short_way_until_it_is_green(self):
        first = self.squash(self.pull(2, {"backend/apps/b.py": "1\n"}))
        red = self.github.check(first, "push", "main")[1]
        red["conclusion"] = "failure"
        _, merge = self.one()
        self.doubt(merge, "main is red")
        red["conclusion"] = "success"
        self.ask(merge)

    def test_a_run_cut_off_by_a_newer_merge_is_not_red(self):
        first = self.squash(self.pull(2, {"docs/b.md": "1\n"}))
        self.github.check(first, "push", "main", conclusion="cancelled")
        _, merge = self.one()
        self.ask(merge)

    def test_what_is_live_must_be_checked_by_main_first(self):
        ahead = self.squash(self.pull(2, {"backend/apps/b.py": "1\n"}))
        self.go_live(ahead, "server")
        self.github.live_check(ahead)
        _, merge = self.one()
        self.doubt(merge, "main has not finished checking", live_proof.NotYet)
        running = self.github.check(ahead, "push", "main")
        running[1].update(status="in_progress", conclusion=None)
        self.doubt(merge, "still running", live_proof.NotYet)
        running[1].update(status="completed", conclusion="success")
        self.ask(merge)

    # ---- 4. it does not vouch for itself ----

    def test_what_checks_or_releases_the_game_never_takes_the_short_way(self):
        for number, name in enumerate(
            (
                ".github/workflows/backend-tests.yml",
                ".github/actions/x/action.yml",
                "tool/promote_live.py",
                "tool/live_proof.py",
                "tool/deployed_check.py",
                "tool/by_path.py",
                "docs/dev/main-ruleset.json",
                "justfile",
                "backend/justfile",
                "frontend/tool/run_harness.sh",
                ".claude/guardrails/tests/test_workflows.py",
                ".claude/guardrails/tests/test_heavy.py",
                ".claude/guardrails/tests/waits.py",
                ".claude/settings.json",
                "tool/names.txt",
                "backend/vercel.json",
                "backend/uv.lock",
                "backend/tests/tiers.py",
                "frontend/dart_test.yaml",
            ),
            start=10,
        ):
            with self.subTest(name):
                old = self.root / name
                text = old.read_text() if old.is_file() else ""
                merge = self.squash(self.pull(number, {name: text + "\n"}))
                self.doubt(merge, f"what checks or releases it ({name})")
                self.github.check(merge, "push", "main")

    FREE = (
        "tool/film/look.py",
        ".claude/guardrails/tests/test_play_verdict.py",
        "backend/tests/onuw/conftest.py",
        "frontend/pubspec.yaml",
        "frontend/pubspec.lock",
    )

    def test_what_neither_checks_nor_releases_the_game_is_like_any_file(self):
        self.ask(self.squash(self.pull(2, dict.fromkeys(self.FREE, "1\n"))))

    def test_a_free_file_loosens_nothing_else(self):
        """Every required check at the first attempt, and one held file beside it holds."""
        free = dict.fromkeys(self.FREE, "1\n")
        for number, (field, value, why) in enumerate(
            (
                ("conclusion", "failure", "failure"),
                ("conclusion", "skipped", "skipped"),
                ("run_attempt", 2, "attempt"),
            ),
            start=10,
        ):
            with self.subTest(field, value=value):
                pull = self.pull(number, {**free, "docs/a.md": f"{number}\n"})
                run = next(
                    r
                    for r in self.github.runs
                    if r["head_sha"] == pull["head"]["sha"] and "backend" in r["path"]
                )
                kept = dict(run)
                if field == "conclusion":
                    for job in self.github.jobs[run["id"]]:
                        job["conclusion"] = value
                run[field] = value
                merge = self.squash(pull)
                self.doubt(merge, why)
                run.update(kept)
                for job in self.github.jobs[run["id"]]:
                    job["conclusion"] = "success"
                self.ask(merge)
                self.github.check(merge, "push", "main")
        held = self.squash(self.pull(20, {**free, "x": "1\n", "tool/heavy.py": "1\n"}))
        self.doubt(held, "(tool/heavy.py)")

    def test_a_migration_beside_a_free_file_waits(self):
        more = {"backend/apps/core/migrations/0099_x.py": "1\n"}
        merge = self.squash(self.pull(2, {**dict.fromkeys(self.FREE, "1\n"), **more}))
        self.doubt(merge, "migration")

    def test_it_also_waits_when_an_earlier_unchecked_merge_changed_them(self):
        tool = self.squash(self.pull(2, {"tool/x.toml": "1\n"}))
        _, merge = self.one()
        self.doubt(merge, "tool/x.toml")
        self.github.check(tool, "push", "main")  # main has checked it in full since
        self.ask(merge)

    # ---- 5 and 6. migrations, and changes without a pull request ----

    def test_a_migration_since_what_the_server_serves_waits(self):
        path = "backend/apps/core/migrations/0099_x.py"
        older = self.squash(self.pull(2, {path: "1\n"}))
        self.github.check(older, "push", "main")
        self.go_live(older, "app")
        _, merge = self.one()
        self.doubt(merge, "migration")

    def test_a_commit_without_a_pull_request_waits(self):
        self.sh("switch", "-q", "--detach", "origin/main")
        self.write({"backend/apps/b.py": "1\n"})
        self.commit("by hand")
        self.sh("push", "-q", "origin", "HEAD:main")
        _, merge = self.one()
        self.doubt(merge, "exactly one pull request")

    def test_a_description_that_failed_last_waits(self):
        pull, merge = self.one()
        head = pull["head"]["sha"]
        late = self.github.check(head, "pull_request", "b1")
        for run in late[:2]:
            self.github.runs.remove(run)
        late[2]["conclusion"] = "failure"
        self.doubt(merge, "did not pass on #1")

    def test_a_migration_waits_even_when_a_later_merge_took_it_out(self):
        name = "backend/apps/core/migrations/0099_x.py"
        self.squash(self.pull(5, {name: "1\n"}))
        _, merge = self.one({name: None})
        self.doubt(merge, "carries a migration")

    # ---- 7. nothing new on a broken game ----

    def broken(self) -> str:
        """A change went live and its live check failed."""
        bad = self.squash(self.pull(5, {"backend/apps/a.py": "broken\n"}))
        self.go_live(bad, "server")
        self.github.check(bad, "push", "main")
        self.github.live_check(bad, "failure")
        return bad

    def test_after_a_failed_live_check_a_new_change_waits(self):
        self.broken()
        _, merge = self.one({"backend/apps/b.py": "new\n"})
        self.doubt(merge, "broken game")
        self.github.live_check(self.main_before(merge))  # what is live passes after all
        self.ask(merge)

    def main_before(self, merge: str) -> str:
        return self.sh("rev-parse", f"{merge}^")

    def test_a_live_check_cut_off_not_due_or_by_hand_never_mends_a_failed_one(self):
        self.broken()
        live = self.squash(self.pull(6, {"backend/apps/b.py": "2\n"}))
        self.go_live(live, "server")
        self.github.check(live, "push", "main")
        _, merge = self.one({"backend/apps/c.py": "new\n"})
        run = self.github.live_check(live, "cancelled")
        self.doubt(merge, "broken game")
        run.update(conclusion="success", event="workflow_dispatch")
        self.doubt(merge, "broken game")
        run.update(event="push")
        (_, tried) = self.github.jobs[run["id"]]
        tried["conclusion"] = "skipped"
        self.doubt(merge, "broken game")
        for strange in ("neutral", "cancelled", None):
            tried["conclusion"] = strange
            self.doubt(merge, "Live game works after the merge")
        tried["conclusion"] = "success"
        self.ask(merge)
        run = self.github.live_check(live, "failure")
        run.update(event="workflow_dispatch")
        self.doubt(merge, "broken game")

    def test_a_red_live_check_run_again_and_cut_off_is_not_forgotten(self):
        bad = self.broken()
        _, merge = self.one({"backend/apps/c.py": "new\n"})
        (run,) = [r for r in self.runs(bad) if r["conclusion"] == "failure"]
        for status, conclusion in (
            ("queued", None),
            ("in_progress", None),
            ("completed", "cancelled"),
        ):
            with self.subTest(status, ended=conclusion):
                run.update(run_attempt=2, status=status, conclusion=conclusion)
                self.doubt(merge, "broken game")

    def test_a_try_that_passed_off_mains_line_opens_nothing(self):
        aside = self.pull(8, {"docs/x.md": "1\n"})["head"]["sha"]
        _, merge = self.one()
        self.github.live_check(aside)
        self.doubt(merge, "broken game")

    def test_releases_without_a_try_go_on_up_to_the_most_there_may_be(self):
        most = mock.patch.object(live_proof, "AT_MOST", 2)
        most.start()
        self.addCleanup(most.stop)
        for number in (5, 6, 7):
            live = self.squash(self.pull(number, {"backend/apps/a.py": f"{number}\n"}))
            self.go_live(live, "server")
            self.github.check(live, "push", "main")
            self.github.live_check(live, tried="skipped")
            _, merge = self.one({"backend/apps/b.py": f"{number}\n"})
            if number < 7:
                self.ask(merge)
            else:
                self.doubt(merge, "broken game")
            self.github.pulls.pop()
            self.sh("push", "-qf", "origin", f"{live}:main")

    def test_a_way_back_across_a_migration_waits(self):
        name = "backend/apps/core/migrations/0099_x.py"
        self.squash(self.pull(5, {name: "1\n"}))
        self.squash(self.pull(6, {name: None, "backend/apps/a.py": "broken\n"}))
        live = self.main()
        self.go_live(live)
        self.github.check(live, "push", "main")
        self.github.live_check(live, "failure")
        _, merge = self.one({"backend/apps/a.py": "1\n"})
        self.assertEqual(self.sh("diff", "--name-only", self.first, merge), "")
        self.doubt(merge, "crosses a migration")

    def test_a_way_back_to_a_tree_that_passed_its_live_check_is_proved(self):
        self.broken()
        _, merge = self.one({"backend/apps/a.py": "1\n"})
        self.assertIn("#1's own checks", self.ask(merge))

    def test_a_way_back_waits_when_that_tree_never_passed_or_is_below_the_floor(self):
        bad = self.broken()
        _, merge = self.one({"backend/apps/a.py": "1\n"})
        self.floor = bad
        self.doubt(merge, "rollback floor")
        self.floor = self.first
        for run in self.github.runs:
            if run["path"].endswith("deployed-check.yml"):
                run["conclusion"] = "failure"
        self.doubt(merge, "broken game")

    def test_a_revert_with_something_else_merged_between_waits(self):
        self.broken()
        self.squash(self.pull(6, {"docs/b.md": "1\n"}))
        _, merge = self.one({"backend/apps/a.py": "1\n"})
        self.doubt(merge, "broken game")

    def test_a_live_check_run_again_later_says_nothing_of_the_old_tree(self):
        old = self.squash(self.pull(5, {"backend/apps/a.py": "broken\n"}))
        self.github.live_check(old).update(run_attempt=2)  # after the fix was live
        live = self.squash(self.pull(6, {"backend/apps/a.py": "3\n"}))
        self.go_live(live)
        self.github.check(live, "push", "main")
        self.github.live_check(live, "failure")
        _, merge = self.one({"backend/apps/a.py": "broken\n"})
        self.doubt(merge, "broken game")

    # ---- the joined branch ----

    def group(self) -> tuple[str, str]:
        """Two changes checked only as one joined branch: (its tip, the last merge)."""
        base = self.main()
        a = self.pull(1, {"backend/apps/a.py": "2\n"})
        b = self.pull(2, {"frontend/lib/a.dart": "2\n"}, on=base)
        self.sh("switch", "-q", "--detach", a["head"]["sha"])
        self.sh("merge", "-q", "--no-edit", b["head"]["sha"])
        tip = self.sh("rev-parse", "HEAD")
        self.sh("push", "-q", "origin", f"{tip}:refs/heads/release/1-2")
        self.squash(a)
        return tip, self.squash(b)

    def test_a_group_is_proved_by_its_joined_branch(self):
        tip, merge = self.group()
        self.doubt(merge, "has no run")
        self.github.check(tip, "push", "release/1-2")
        self.assertIn("joined checks of release/1-2", self.ask(merge))

    def test_a_joined_branch_that_needed_a_second_attempt_is_not_proof(self):
        tip, merge = self.group()
        self.github.check(tip, "push", "release/1-2")[1]["run_attempt"] = 2
        self.doubt(merge, "second attempt")

    def test_a_joined_branch_with_another_tree_or_another_name_proves_nothing(self):
        tip, merge = self.group()
        self.github.check(tip, "push", "release/1-2")
        self.sh(
            "push", "-q", "origin", f"{tip}:refs/heads/mine", ":refs/heads/release/1-2"
        )
        self.doubt(merge, "no joined branch")
        self.sh("switch", "-q", "--detach", tip)
        self.write({"backend/apps/a.py": "3\n"})
        other = self.commit("more")
        self.sh("push", "-q", "origin", f"{other}:refs/heads/release/1-2")
        self.github.check(other, "push", "release/1-2")
        self.doubt(merge, "no joined branch")

    def test_a_merge_that_is_no_longer_the_newest_waits(self):
        _, merge = self.one()
        self.squash(self.pull(2, {"docs/b.md": "1\n"}))
        self.doubt(merge, "newer merge")

    def test_an_answer_cut_short_or_of_another_shape_is_a_doubt(self):
        _, merge = self.one()
        for answer, says in (
            ({"workflow_runs": [{}] * 100}, "cut short"),
            ({"message": "x"}, "does not understand"),
            (None, "does not understand"),
        ):
            with self.subTest(says):
                self.api = lambda _path, answer=answer: answer
                self.doubt(merge, says)


if __name__ == "__main__":
    unittest.main()
