"""The watch's alarm (tool/live_watch.py): when it rings, whom it tells, what it may say.

Run with: uv run --no-project python .claude/guardrails/tests/test_live_watch.py
"""

import re
import sys
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import by_path  # noqa: E402

NOW = datetime(2026, 12, 24, 9, 17, tzinfo=UTC)
URL = "https://example.test/run/1"
# what the check really said on 17 and 23 December 2026
SOCKET = (
    "a deal and a restart are heard on the socket: guest 2 did not hear play again:"
    " the server closed the socket"
)
DATABASE = (
    "its database and Redis answer: the server answered 503: database failed, redis ok."
    " A failed database: Neon (suspended at the month's limit, or down); a failed redis:"
    " Upstash (over its monthly commands, or down). Look in their consoles."
)


class FakeGitHub:
    def __init__(self):
        self.issues = []
        self.comments = []

    def find(self, title, state):
        return next(
            (
                i
                for i in reversed(self.issues)
                if i["title"] == title and state in ("all", i["state"])
            ),
            None,
        )

    def open(self, title, text):
        number = len(self.issues) + 1
        self.issues.append(
            {
                "number": number,
                "title": title,
                "body": text,
                "state": "open",
                "assignees": [],
            }
        )
        return number

    def change(self, number, **fields):
        self.issues[number - 1].update(fields)

    def comment(self, number, text):
        self.comments.append((number, text))

    def assign(self, number, who):
        self.issues[number - 1]["assignees"].append(who)


class TheAlarm(unittest.TestCase):
    def setUp(self):
        self.tool = by_path.load(ROOT / "tool" / "live_watch.py")
        self.github = FakeGitHub()

    def look(self, *answers):
        left, self.slept = iter(answers), []
        return self.tool.look(lambda: next(left), sleep=self.slept.append)

    def say(self, verdict, *parts, **more):
        self.tool.say(
            self.github,
            verdict,
            list(parts),
            url=URL,
            owner="the-owner",
            now=NOW,
            **more,
        )

    def test_a_pass_is_one_look(self):
        self.assertEqual(self.look([]), ("ok", []))
        self.assertEqual(self.slept, [])

    def test_a_failure_that_passes_two_minutes_later_is_a_hiccup_that_names_its_part(
        self,
    ):
        self.assertEqual(self.look([DATABASE], []), ("hiccup", ["the database"]))
        self.assertEqual(self.slept, [120])
        self.assertEqual(
            self.look([SOCKET], []), ("hiccup", ["a deal heard on the socket"])
        )

    def test_two_failures_are_down_even_of_different_parts(self):
        self.assertEqual(self.look([DATABASE], [SOCKET])[0], "down")

    def test_every_step_of_the_check_has_its_own_word(self):
        code = (ROOT / "tool" / "deployed_check.py").read_text()
        run = code[code.index("def run(") : code.index("def stop_like_ctrl_c")]
        steps = set(re.findall(r'(?m)^\s*(?:steps\.append\(\()?\(?"([^"]+)",', run))
        self.assertGreaterEqual(len(steps), 5, steps)
        for step in steps - {"the merged commit is live"}:  # the watch waits for none
            with self.subTest(step=step):
                self.assertNotEqual(
                    self.tool.parts_of([f"{step}: x"]), [self.tool.WATCH]
                )

    def test_a_paused_vercel_is_the_owners(self):
        self.assertEqual(
            self.tool.parts_of(
                ["the server's health: GET x answered 503 text/plain, wanted 200 JSON."
                 " It began: 'DEPLOYMENT_PAUSED'"]
            ),
            [self.tool.VERCEL],
        )  # fmt: skip

    def test_the_first_red_watch_opens_an_issue_with_nobody_on_it(self):
        self.say("down", "Start and Join")
        (issue,) = self.github.issues
        self.assertEqual(
            (issue["state"], issue["assignees"]), ("open", []), issue["title"]
        )
        self.assertIn("Start and Join", issue["body"])

    def test_still_red_puts_the_owner_on_the_same_issue_once(self):
        for _ in range(3):
            self.say("down", "Start and Join")
        (issue,) = self.github.issues
        self.assertEqual(issue["assignees"], ["the-owner"])

    def test_a_part_only_the_owner_can_mend_tells_them_at_once(self):
        for part in self.tool.OWNERS:
            with self.subTest(part=part):
                self.github = FakeGitHub()
                self.say("down", part)
                self.assertEqual(self.github.issues[0]["assignees"], ["the-owner"])

    def test_a_pass_or_a_hiccup_closes_it_and_the_next_failure_opens_a_new_one(self):
        for verdict in ("ok", "hiccup"):
            with self.subTest(verdict=verdict):
                self.github = FakeGitHub()
                self.say("down", "the app")
                self.say(verdict, *(["the app"] if verdict == "hiccup" else []))
                self.assertEqual(self.github.issues[0]["state"], "closed")
                self.say("down", "the app")
                self.assertEqual(self.github.issues[-1]["state"], "open")

    def test_a_pass_with_nothing_open_says_nothing(self):
        self.say("ok", before=NOW - timedelta(hours=3))
        self.assertEqual((self.github.issues, self.github.comments), ([], []))

    def test_hiccups_and_late_watches_are_lines_on_one_closed_issue_told_to_nobody(
        self,
    ):
        self.say("hiccup", "the database")
        self.say("hiccup", "the app", before=NOW - timedelta(hours=29))
        (issue,) = self.github.issues
        self.assertEqual((issue["state"], issue["assignees"]), ("closed", []))
        self.assertEqual(self.github.comments, [])
        lines = [x for x in issue["body"].splitlines() if x.startswith("- ")]
        self.assertEqual(len(lines), 3)
        self.assertIn("29 hours", lines[0])
        self.assertIn("the database", lines[-1])

    def test_the_hiccups_issue_does_not_grow_without_end(self):
        for _ in range(self.tool.KEPT + 5):
            self.say("hiccup", "the app")
        self.assertEqual(self.github.issues[0]["body"].count("\n- "), self.tool.KEPT)

    def test_an_issue_never_says_what_a_server_answered(self):
        secret = "table ABCDE is still in a game"
        verdict, parts = self.look(*[[f"Start and Join: {secret}", secret]] * 2)
        self.say(verdict, *parts)
        self.assertNotIn("ABCDE", str(self.github.issues))
        self.assertEqual(
            self.tool.heard("failure", "down", f"the app|{secret}")[1], ["the app"]
        )

    def test_a_watch_that_broke_before_its_verdict_is_down_not_silent(self):
        self.assertEqual(
            self.tool.heard("failure", "", ""), ("down", [self.tool.WATCH])
        )

    def test_a_rehearsal_leaves_the_real_issues_alone_and_puts_nobody_on_its_own(self):
        self.say("down", "the app")
        for verdict in ("down", "down", "hiccup"):
            self.say(verdict, "the database", rehearsal=True)
        real, *own = self.github.issues
        self.assertEqual(real["state"], "open")
        self.assertEqual([i["state"] for i in own], ["closed", "closed"])
        for issue in own:
            self.assertTrue(issue["title"].startswith("rehearsal: "), issue["title"])
            self.assertEqual(issue["assignees"], [])


class TheWorkflow(unittest.TestCase):
    def setUp(self):
        path = ROOT / ".github" / "workflows" / "live-watch.yml"
        self.code = "\n".join(
            line.split("#", 1)[0] for line in path.read_text().splitlines()
        )

    def test_only_the_job_that_keeps_the_issues_may_write_and_only_issues(self):
        before, say = self.code.split("\n  say:\n")
        self.assertNotRegex(before, r": write\b")
        self.assertEqual(re.findall(r"(\w+): write\b", say), ["issues"])

    def test_off_main_it_can_only_rehearse(self):
        self.assertIn("github.ref == 'refs/heads/main' || inputs.rehearse", self.code)

    def test_a_red_look_still_reaches_the_job_that_says_so(self):
        self.assertIn("needs: watch", self.code)
        self.assertIn("!cancelled()", self.code)


if __name__ == "__main__":
    unittest.main()
