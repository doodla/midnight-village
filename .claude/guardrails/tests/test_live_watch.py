"""The watch's alarm (tool/live_watch.py): when it rings, whom it tells, what it may say.

Run with: uv run --no-project python .claude/guardrails/tests/test_live_watch.py
"""

import http.client
import io
import itertools
import json
import re
import subprocess
import sys
import unittest
import urllib.error
from contextlib import redirect_stdout
from datetime import UTC, datetime, timedelta
from email.message import Message
from pathlib import Path
from unittest import mock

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

    def test_however_a_step_breaks_it_is_that_steps_failure_and_gets_a_second_look(
        self,
    ):
        check = by_path.load(ROOT / "tool" / "deployed_check.py")
        for error in (
            TimeoutError("timed out"),
            ConnectionResetError(),
            http.client.IncompleteRead(b""),
            KeyError("table"),
        ):
            with (
                self.subTest(error=error),
                mock.patch.object(check, "check_health"),
                mock.patch.object(check, "start_and_join"),
                mock.patch.object(check, "deal_is_heard", side_effect=[error, None]),
                redirect_stdout(io.StringIO()),
            ):
                verdict = self.tool.look(
                    lambda: check.run("https://api.test", sockets=True),
                    sleep=lambda _s: None,
                )
                self.assertEqual(verdict, ("hiccup", ["a deal heard on the socket"]))

    def test_a_paused_vercel_named_only_in_its_header_is_the_owners(self):
        check = by_path.load(ROOT / "tool" / "deployed_check.py")
        for code in ("DEPLOYMENT_PAUSED", "DEPLOYMENT_DISABLED"):
            headers = Message()
            headers["x-vercel-error"] = code
            headers["Content-Type"] = "application/json"
            paused = urllib.error.HTTPError(
                "https://api.test", 503, "", headers, io.BytesIO(b'{"error": {}}')
            )
            with (
                self.subTest(code=code),
                mock.patch.object(check.urllib.request, "urlopen", side_effect=paused),
                mock.patch.object(check.beside("deployed_deep").time, "sleep"),
                redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(
                    self.tool.parts_of(check.run("https://api.test", deep=True)),
                    [self.tool.VERCEL],
                )

    def test_a_failed_database_is_named_whatever_word_says_why(self):
        check = by_path.load(ROOT / "tool" / "deployed_check.py")
        for why in (None, "slow", "slow_query", "refused", "error", "a new word"):
            body = {"status": "failed", "database": "failed", "redis": "ok"}
            answer = json.dumps(body | ({"database_why": why} if why else {})).encode()
            with (
                self.subTest(why=why),
                mock.patch.object(check, "call", return_value=(503, {}, answer)),
                mock.patch.object(check, "check_health"),
                mock.patch.object(check, "start_and_join"),
                mock.patch.object(check.beside("deployed_deep").time, "sleep"),
                redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(
                    self.tool.parts_of(check.run("https://api.test", deep=True)),
                    ["the database"],
                )

    def test_each_steps_line_ends_with_its_seconds_and_what_is_handed_on_does_not(self):
        check = by_path.load(ROOT / "tool" / "deployed_check.py")
        slow = check.Failed("the server answered 500")
        ticks = itertools.count(0, 1.3)
        with (
            mock.patch.object(check, "check_health"),
            mock.patch.object(check, "start_and_join", side_effect=slow),
            mock.patch.object(check.time, "monotonic", side_effect=ticks),
            redirect_stdout(io.StringIO()) as out,
        ):
            failures = check.run("https://api.test")
        self.assertEqual(
            out.getvalue().splitlines(),
            [
                "ok    the server's health (1.3 s)",
                "FAIL  Start and Join: the server answered 500 (1.3 s)",
            ],
        )
        self.assertEqual(failures, ["Start and Join: the server answered 500"])
        self.assertEqual(self.tool.parts_of(failures), ["Start and Join"])

    def test_a_watch_cut_off_in_its_second_look_has_handed_on_the_first(self):
        told = []

        def cut_off(_seconds):
            raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt), redirect_stdout(io.StringIO()):
            self.tool.look(lambda: [SOCKET], sleep=cut_off, hand_on=told.append)
        self.assertEqual(told, [["a deal heard on the socket"]])
        self.assertEqual(self.tool.heard("failure", "", told[0][0]), ("down", told[0]))
        self.say("down", *told[0], cut=True)
        self.assertIn("could not finish", self.github.issues[0]["body"])
        self.assertNotIn("twice", self.github.issues[0]["body"])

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
        self.say("ok")
        self.tool.say_if_late(self.github, NOW - timedelta(hours=3), url=URL, now=NOW)
        self.assertEqual((self.github.issues, self.github.comments), ([], []))

    def test_hiccups_and_late_watches_are_lines_on_one_closed_issue_told_to_nobody(
        self,
    ):
        self.say("hiccup", "the database")
        self.say("hiccup", "the app")
        self.tool.say_if_late(self.github, NOW - timedelta(hours=29), url=URL, now=NOW)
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


class GitHubItself(unittest.TestCase):
    """The alarm rings although GitHub answers badly now and then."""

    ENV = {
        "GITHUB_REPOSITORY": "o/r",
        "GITHUB_REPOSITORY_OWNER": "o",
        "GITHUB_SERVER_URL": "https://example.test",
        "GITHUB_RUN_ID": "1",
        "RESULT": "failure",
        "VERDICT": "down",
        "PARTS": "the app",
    }

    def run_say(self, answer):
        tool = by_path.load(ROOT / "tool" / "live_watch.py")
        asked = []

        def gh(command, **_):
            asked.append(" ".join(command))
            return subprocess.CompletedProcess(command, *answer(asked[-1]))

        with (
            mock.patch.dict("os.environ", self.ENV),
            mock.patch.object(tool.subprocess, "run", gh),
            mock.patch.object(tool.time, "sleep"),
            redirect_stdout(io.StringIO()) as said,
        ):
            try:
                tool.main(["say"])
            except tool.NoAnswer:
                pass
        return asked, said.getvalue()

    def test_the_issue_is_opened_though_the_earlier_runs_cannot_be_read(self):
        asked, said = self.run_say(
            lambda what: (
                (1, "", "HTTP 502")
                if "/runs" in what
                else (0, "[]" if "creator=" in what else '{"number": 1}', "")
            )
        )
        opened = [i for i, x in enumerate(asked) if x.endswith("/issues --input -")]
        read = [i for i, x in enumerate(asked) if "/runs" in x]
        self.assertEqual(len(opened), 1, asked)
        self.assertLess(opened[0], read[0])
        self.assertIn("HTTP 502", said)

    def test_a_call_that_fails_once_is_asked_again(self):
        failed = []

        def answer(what):
            if what not in failed:
                failed.append(what)
                return 1, "", "HTTP 502"
            if "/runs" in what:
                return 0, '{"workflow_runs": []}', ""
            return 0, "[]" if "creator=" in what else '{"number": 1}', ""

        asked, _ = self.run_say(answer)
        self.assertEqual(sum(x.endswith("/issues --input -") for x in asked), 2)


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
        self.assertRegex(
            self.code,
            r"(?m)^    if: github\.ref == 'refs/heads/main' \|\| inputs\.rehearse$",
        )

    def test_a_red_look_still_reaches_the_job_that_says_so(self):
        self.assertIn("needs: watch", self.code)
        self.assertIn(
            "    if: ${{ !cancelled() && needs.watch.result != 'skipped' }}\n",
            self.code,
        )

    def test_a_look_past_its_limit_is_a_failed_step_not_a_cancelled_job(self):
        job, step = map(int, re.findall(r"timeout-minutes: (\d+)", self.code)[:2])
        self.assertLess(step, job)


if __name__ == "__main__":
    unittest.main()
