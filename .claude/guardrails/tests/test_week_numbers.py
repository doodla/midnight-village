"""tool/week_numbers.py: the week's numbers from small fake GitHub answers, no network.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import contextlib
import io
import json
import sys
import unittest
from datetime import date
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402
from github_checks import DRAFT_STEP, NOT_ON_A_DRAFT  # noqa: E402

week = by_path.load(REPO / "tool" / "week_numbers.py")

END = date(2026, 12, 11)


def pull(number, opened, merged, ref, sha, updated=None, title=None):
    return {
        "number": number,
        "title": title or f"piece {number}",
        "created_at": opened,
        "merged_at": merged,
        "updated_at": updated or merged or opened,
        "head": {"ref": ref, "sha": sha},
    }


def commit(sha, at, parents=1):
    return {
        "sha": sha,
        "commit": {"committer": {"date": at}},
        "parents": [{}] * parents,
    }


def run(
    rid,
    name,
    sha,
    created,
    updated,
    conclusion="success",
    attempt=1,
    event="pull_request",
):
    return {
        "id": rid,
        "name": name,
        "head_sha": sha,
        "created_at": created,
        "updated_at": updated,
        "status": "completed",
        "conclusion": conclusion,
        "run_attempt": attempt,
        "event": event,
    }


def job(name, started, completed, conclusion="success", attempt=1):
    return {
        "name": name,
        "started_at": started,
        "completed_at": completed,
        "conclusion": conclusion,
        "run_attempt": attempt,
    }


class FakeGitHub:
    def __init__(self):
        self.routes = {}
        self.asked = []

    def serve(self, path, found, key=None, **params):
        self.routes[(path, tuple(sorted(params.items())))] = (found, key)

    def get(self, path, **params):
        self.asked.append(path)
        extra = {k: v for k, v in params.items() if k not in ("per_page", "page")}
        found, key = self.routes[(path, tuple(sorted(extra.items())))]
        found = found if params.get("page", 1) == 1 else []
        return {key: found} if key else found


PULLS = ("pulls", {"state": "closed", "sort": "updated", "direction": "desc"})


def table() -> FakeGitHub:
    gh = FakeGitHub()
    gh.serve(
        "pulls",
        [
            pull(10, "2026-12-10T08:00:00Z", "2026-12-10T20:00:00Z", "a", "s3"),
            pull(11, "2026-12-09T10:00:00Z", "2026-12-09T11:30:00Z", "b", "t1"),
            pull(12, "2026-12-06T00:00:00Z", "2026-12-06T03:30:00Z", "c", "u1"),
            pull(
                13,
                "2026-12-05T09:00:00Z",
                None,
                "d",
                "v1",
                updated="2026-12-05T10:00:00Z",
            ),
            pull(
                9,
                "2026-12-01T09:00:00Z",
                "2026-12-03T09:00:00Z",
                "old",
                "w1",
                updated="2026-12-04T09:00:00Z",
            ),
        ],
        **PULLS[1],
    )
    gh.serve(
        "pulls/10/commits",
        [
            commit("s1", "2026-12-10T08:30:00Z"),
            commit("s2", "2026-12-10T14:00:00Z"),
            commit("s3", "2026-12-10T16:00:00Z", parents=2),
        ],
    )
    gh.serve(
        "actions/runs",
        [
            run(
                1, "Backend Tests", "s1", "2026-12-10T08:35:00Z", "2026-12-10T09:05:00Z"
            ),
            run(
                2,
                "PR Description",
                "s1",
                "2026-12-10T08:35:00Z",
                "2026-12-10T08:36:00Z",
                "failure",
            ),
            run(
                5,
                "PR Description",
                "s1",
                "2026-12-10T09:30:00Z",
                "2026-12-10T09:31:00Z",
            ),
            run(
                3,
                "Backend Tests",
                "s2",
                "2026-12-10T14:05:00Z",
                "2026-12-10T14:50:00Z",
                attempt=2,
            ),
            run(
                4, "Backend Tests", "s3", "2026-12-10T16:05:00Z", "2026-12-10T16:15:00Z"
            ),
            run(
                6,
                "Backend Tests",
                "elsewhere",
                "2026-12-10T16:05:00Z",
                "2026-12-10T16:15:00Z",
            ),
        ],
        key="workflow_runs",
        branch="a",
    )
    gh.serve(
        "actions/runs/1/jobs",
        [job("backend", "2026-12-10T08:36:00Z", "2026-12-10T08:46:00Z")],
        key="jobs",
        filter="all",
    )
    gh.serve(
        "actions/runs/2/jobs",
        [job("description", "2026-12-10T08:35:00Z", "2026-12-10T08:36:00Z", "failure")],
        key="jobs",
        filter="all",
    )
    gh.serve(
        "actions/runs/5/jobs",
        [job("description", "2026-12-10T09:30:00Z", "2026-12-10T09:31:00Z")],
        key="jobs",
        filter="all",
    )
    gh.serve(
        "actions/runs/3/jobs",
        [
            job(
                "backend", "2026-12-10T14:05:00Z", "2026-12-10T14:20:00Z", "failure", 1
            ),
            job(
                "backend", "2026-12-10T14:30:00Z", "2026-12-10T14:50:00Z", "success", 2
            ),
        ],
        key="jobs",
        filter="all",
    )
    gh.serve(
        "actions/runs/4/jobs",
        [job("backend", "2026-12-10T16:05:00Z", "2026-12-10T16:15:00Z")],
        key="jobs",
        filter="all",
    )
    gh.serve("pulls/11/commits", [commit("t1", "2026-12-09T10:30:00Z")])
    gh.serve(
        "actions/runs",
        [run(7, "Backend Tests", "t1", "2026-12-09T10:35:00Z", "2026-12-09T10:41:00Z")],
        key="workflow_runs",
        branch="b",
    )
    gh.serve(
        "actions/runs/7/jobs",
        [job("backend", "2026-12-09T10:35:00Z", "2026-12-09T10:40:00Z")],
        key="jobs",
        filter="all",
    )
    gh.serve("pulls/12/commits", [commit("u1", "2026-12-06T00:30:00Z")])
    gh.serve("actions/runs", [], key="workflow_runs", branch="c")
    gh.serve(
        "actions/runs",
        [
            run(
                20,
                "Backend Tests",
                "m1",
                "2026-12-08T10:00:00Z",
                "2026-12-08T10:50:00Z",
                attempt=2,
                event="push",
            ),
            run(
                21,
                "Flutter Tests",
                "m2",
                "2026-12-08T11:00:00Z",
                "2026-12-08T11:30:00Z",
                event="push",
            ),
        ],
        key="workflow_runs",
        branch="main",
        created="2026-12-05T00:00:00Z..2026-12-12T00:00:00Z",
    )
    gh.serve(
        "actions/runs/20/jobs",
        [
            job(
                "backend", "2026-12-08T10:00:00Z", "2026-12-08T10:20:00Z", "failure", 1
            ),
            job(
                "backend", "2026-12-08T10:30:00Z", "2026-12-08T10:50:00Z", "success", 2
            ),
        ],
        key="jobs",
        filter="all",
    )
    return gh


class WeekNumbers(unittest.TestCase):
    def test_a_week_is_seven_days_ending_on_the_date(self):
        start, stop = week.window(END)
        self.assertEqual(str(start), "2026-12-05 00:00:00+00:00")
        self.assertEqual(str(stop), "2026-12-12 00:00:00+00:00")

    def test_only_pulls_merged_in_the_week_are_counted(self):
        found = week.gather(table(), END)
        self.assertEqual([p["number"] for p in found["pulls"]], [12, 11, 10])
        self.assertEqual(found["merged"], 3)

    def test_hours_are_opened_to_merged_each_and_the_median(self):
        found = week.gather(table(), END)
        hours = {p["number"]: p["hours"] for p in found["pulls"]}
        self.assertEqual(hours, {10: 12.0, 11: 1.5, 12: 3.5})
        self.assertEqual(found["numbers"]["hours"]["median"], 3.5)

    def test_a_push_of_new_code_after_a_green_push_is_a_round(self):
        found = week.gather(table(), END)
        rounds = {p["number"]: p["rounds"] for p in found["pulls"]}
        self.assertEqual(rounds[10], 1)
        self.assertEqual(rounds[11], 0)
        self.assertEqual(found["numbers"]["rounds"], {"total": 1, "mean": 0.5})

    def test_a_push_that_only_merges_main_is_not_a_round(self):
        found = week.gather(table(), END)
        self.assertEqual({p["number"]: p["rounds"] for p in found["pulls"]}[10], 1)

    def test_a_fix_after_a_red_push_is_not_a_round(self):
        gh = table()
        gh.serve(
            "actions/runs",
            [
                run(
                    1,
                    "Backend Tests",
                    "s1",
                    "2026-12-10T08:35:00Z",
                    "2026-12-10T09:05:00Z",
                    "failure",
                ),
                run(
                    3,
                    "Backend Tests",
                    "s2",
                    "2026-12-10T14:05:00Z",
                    "2026-12-10T14:50:00Z",
                ),
            ],
            key="workflow_runs",
            branch="a",
        )
        found = week.gather(gh, END)
        self.assertEqual({p["number"]: p["rounds"] for p in found["pulls"]}[10], 0)

    def three_pushes(self, fast="success", total="failure", hand=False, attempts=1):
        """A pull request pushed three times, all as a draft: its numbers."""
        gh, runs, day = table(), [], "2026-12-10T"
        code = [commit(f"d{n}", f"{day}1{n}:00:00Z") for n in (1, 2, 3)]
        gh.serve("pulls/10/commits", code)
        for n in (1, 2, 3):
            start, end = f"{day}1{n}:05:00Z", f"{day}1{n}:15:00Z"
            red = job("Backend Checks", start, end, "failure")
            jobs = [
                job("lint", start, end, fast),
                job(f"tests{NOT_ON_A_DRAFT}", start, end, "skipped"),
                red | {"steps": [{"name": DRAFT_STEP, "conclusion": total}]},
            ]
            if attempts == 2:
                jobs.insert(0, job("lint", start, start, "failure"))
                jobs = [jobs[0], *(j | {"run_attempt": 2} for j in jobs[1:])]
            how = {"conclusion": "failure", "attempt": attempts}
            runs.append(run(30 + n, "Backend Tests", f"d{n}", start, end, **how))
            gh.serve(f"actions/runs/{30 + n}/jobs", jobs, key="jobs", filter="all")
        if hand:
            at = f"{day}13:20:00Z", f"{day}13:30:00Z"
            by_hand = {"event": "workflow_dispatch"}
            runs.append(run(39, "Backend Tests", "d3", *at, **by_hand))
            jobs = [job(name, *at) for name in ("lint", "tests", "Backend Checks")]
            gh.serve("actions/runs/39/jobs", jobs, key="jobs", filter="all")
        gh.serve("actions/runs", runs, key="workflow_runs", branch="a")
        return next(p for p in week.gather(gh, END)["pulls"] if p["number"] == 10)

    def test_a_drafts_push_is_judged_by_its_fast_checks(self):
        self.assertEqual(self.three_pushes()["rounds"], 2)
        self.assertEqual(self.three_pushes(attempts=2)["rounds"], 2)
        for broken in ("failure", "cancelled"):
            self.assertEqual(self.three_pushes(fast=broken)["rounds"], 0)
        self.assertEqual(self.three_pushes(total="skipped")["rounds"], 0)

    def test_a_drafts_red_on_purpose_is_no_false_alarm(self):
        self.assertEqual(self.three_pushes(hand=True)["false_alarms"], [])
        found = self.three_pushes(fast="failure", hand=True)["false_alarms"]
        self.assertEqual([alarm["job"] for alarm in found], ["lint"])

    def test_a_rerun_that_passed_is_a_false_alarm_on_the_branch(self):
        found = week.gather(table(), END)
        ten = next(p for p in found["pulls"] if p["number"] == 10)
        self.assertEqual(
            ten["false_alarms"],
            [{"sha": "s2", "workflow": "Backend Tests", "job": "backend"}],
        )

    def test_a_rerun_that_passed_is_a_false_alarm_on_main(self):
        found = week.gather(table(), END)
        self.assertEqual(
            found["numbers"]["false_alarms"],
            {"total": 2, "on_pull_requests": 1, "on_main": 1},
        )
        self.assertEqual(found["main_false_alarms"][0]["job"], "backend")

    def test_a_description_edit_that_fixes_the_check_is_no_false_alarm(self):
        found = week.gather(table(), END)
        ten = next(p for p in found["pulls"] if p["number"] == 10)
        self.assertNotIn("PR Description", [a["workflow"] for a in ten["false_alarms"]])

    def test_a_run_started_by_hand_that_passed_is_a_false_alarm(self):
        gh = table()
        gh.serve(
            "actions/runs",
            [
                run(
                    1,
                    "Backend Tests",
                    "s1",
                    "2026-12-10T08:35:00Z",
                    "2026-12-10T09:05:00Z",
                    "failure",
                ),
                run(
                    8,
                    "Backend Tests",
                    "s1",
                    "2026-12-10T09:10:00Z",
                    "2026-12-10T09:30:00Z",
                    event="workflow_dispatch",
                ),
            ],
            key="workflow_runs",
            branch="a",
        )
        gh.serve(
            "actions/runs/8/jobs",
            [job("backend", "2026-12-10T09:10:00Z", "2026-12-10T09:30:00Z")],
            key="jobs",
            filter="all",
        )
        gh.serve(
            "actions/runs/1/jobs",
            [job("backend", "2026-12-10T08:36:00Z", "2026-12-10T09:05:00Z", "failure")],
            key="jobs",
            filter="all",
        )
        ten = next(p for p in week.gather(gh, END)["pulls"] if p["number"] == 10)
        self.assertEqual(len(ten["false_alarms"]), 1)

    def test_check_minutes_sum_every_attempt_of_every_run_on_the_pulls_commits(self):
        found = week.gather(table(), END)
        minutes = {p["number"]: p["check_minutes"] for p in found["pulls"]}
        self.assertEqual(minutes, {10: 57.0, 11: 5.0, 12: 0.0})
        self.assertEqual(
            found["numbers"]["check_minutes"], {"total": 62.0, "mean": 20.7}
        )

    def test_a_pull_with_no_runs_has_no_rounds_and_no_minutes(self):
        found = week.gather(table(), END)
        three = next(p for p in found["pulls"] if p["number"] == 12)
        self.assertIsNone(three["rounds"])
        self.assertEqual(three["check_minutes"], 0.0)
        self.assertEqual(three["false_alarms"], [])
        self.assertIn("   #12    3.5       -", week.text(found))

    def test_main_jobs_are_fetched_only_for_commits_that_were_rerun(self):
        gh = table()
        week.gather(gh, END)
        self.assertNotIn("actions/runs/21/jobs", gh.asked)

    def test_a_week_with_nothing_merged_says_so(self):
        gh = FakeGitHub()
        gh.serve(
            "pulls",
            [
                pull(
                    9,
                    "2026-12-01T09:00:00Z",
                    "2026-12-03T09:00:00Z",
                    "old",
                    "w1",
                    updated="2026-12-04T09:00:00Z",
                )
            ],
            **PULLS[1],
        )
        gh.serve(
            "actions/runs",
            [],
            key="workflow_runs",
            branch="main",
            created="2026-12-05T00:00:00Z..2026-12-12T00:00:00Z",
        )
        found = week.gather(gh, END)
        self.assertEqual(found["merged"], 0)
        self.assertIsNone(found["numbers"]["hours"]["median"])
        self.assertEqual(found["numbers"]["check_minutes"], {"total": 0, "mean": None})
        shown = week.text(found)
        self.assertIn("Nothing merged in this week.", shown)
        self.assertIn("median -", shown)

    def test_text_has_a_line_per_number_with_what_it_counts_and_a_row_per_pull(self):
        shown = week.text(week.gather(table(), END))
        for head in (
            "Hours from opened to merged: median 3.5",
            "Rounds of fixes: 1 in all",
            "False alarms: 2 (1 on pull requests, 1 on main)",
            "Check minutes: 62.0 in all",
        ):
            self.assertIn(head, shown)
        for words in week.COUNTS.values():
            self.assertIn(words, shown)
        self.assertEqual(
            sum(line.lstrip().startswith("#") for line in shown.splitlines()), 3
        )

    def test_json_gives_the_same_numbers(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = week.main(["--end", "2026-12-11", "--json"], gh=table())
        self.assertEqual(code, 0)
        found = json.loads(out.getvalue())
        self.assertEqual(found["week"], {"from": "2026-12-05", "to": "2026-12-11"})
        self.assertEqual(found["numbers"]["hours"]["median"], 3.5)
        self.assertEqual(found["counts"], week.COUNTS)


if __name__ == "__main__":
    unittest.main()
