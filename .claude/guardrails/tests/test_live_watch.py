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
import tempfile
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

    def test_a_stage_that_outlasts_its_timer_is_the_timers_not_the_socket(self):
        step = "a deal and a restart are heard on the socket: "
        late = step + "a stage of 5 s did not end by itself: not heard within 9 s"
        self.assertEqual(self.tool.parts_of([late]), ["the timers"])
        self.assertEqual(
            self.tool.heard("failure", "down", "the timers"), ("down", ["the timers"])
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

    def test_a_long_night_down_is_lines_in_the_issue_never_a_message_each(self):
        self.say("down", "the app")
        for _ in range(self.tool.AGAIN_KEPT + 5):
            self.say("down", self.tool.VERCEL)
        (issue,) = self.github.issues
        self.assertEqual(self.github.comments, [])
        self.assertIn("the app", issue["body"].split(self.tool.AGAIN)[0])
        lines = issue["body"].split(self.tool.AGAIN)[1].splitlines()
        self.assertEqual(len(lines), self.tool.AGAIN_KEPT)
        self.assertIn("Look here first", lines[0])
        self.say("ok")
        self.assertEqual(len(self.github.comments), 1)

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
        "UNANSWERED": "false",
    }

    def run_say(self, answer):
        tool = by_path.load(ROOT / "tool" / "live_watch.py")
        asked = []

        def gh(command, **how):
            asked.append(" ".join(command))
            self.assertLessEqual(how.get("timeout", 999), 30, "a call with no limit")
            said = answer(asked[-1])
            if said is None:
                raise subprocess.TimeoutExpired(command, 30)
            return subprocess.CompletedProcess(command, *said)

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

    def test_a_look_nobody_could_say_was_due_is_a_line_where_a_person_sees_it(self):
        for unanswered, lines in (("true", 1), ("false", 0)):
            with (
                self.subTest(unanswered=unanswered),
                mock.patch.dict(self.ENV, UNANSWERED=unanswered),
            ):
                asked, _ = self.run_say(
                    lambda what: (
                        (1, "", "HTTP 502")
                        if "/runs" in what
                        else (0, "[]" if "creator=" in what else '{"number": 1}', "")
                    )
                )
                closed = [x for x in asked if "PATCH" in x]
                self.assertEqual(len(closed), lines, asked)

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

    def test_an_issue_opened_whose_answer_was_lost_is_not_opened_twice(self):
        made = []

        def answer(what):
            if what.endswith("/issues --input -"):
                made.append(what)
                return None
            if "creator=" in what:
                title = "the live game may be down"
                return (
                    0,
                    json.dumps([{"number": 7, "title": title}] if made else []),
                    "",
                )
            return 0, '{"workflow_runs": []}', ""

        asked, said = self.run_say(answer)
        self.assertEqual(len(made), 1, asked)
        self.assertIn("no answer in 30 s", said)

    def test_the_owner_is_put_on_it_though_the_line_fails(self):
        found = [{"number": 7, "title": "the live game may be down", "assignees": []}]
        found[0]["body"] = ""

        def answer(what):
            if "PATCH" in what:
                return 1, "", "HTTP 502"
            return 0, json.dumps(found) if "creator=" in what else "{}", ""

        asked, _ = self.run_say(answer)
        self.assertTrue([x for x in asked if "/assignees" in x], asked)

    def test_a_look_hands_on_its_first_parts_and_then_its_verdict(self):
        tool = by_path.load(ROOT / "tool" / "live_watch.py")
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "out"
            with (
                mock.patch.dict("os.environ", {"GITHUB_OUTPUT": str(out)}),
                redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(tool.main(["look", "--rehearse", "down"]), 1)
            self.assertEqual(
                out.read_text(),
                "verdict=\nparts=Start and Join\nverdict=down\nparts=Start and Join\n",
            )

    def test_no_verdict_is_told_as_a_watch_that_could_not_finish(self):
        tool = by_path.load(ROOT / "tool" / "live_watch.py")
        with (
            mock.patch.dict("os.environ", self.ENV | {"VERDICT": ""}),
            mock.patch.object(tool, "GitHub"),
            mock.patch.object(tool, "say") as say,
            mock.patch.object(tool, "say_if_late"),
            redirect_stdout(io.StringIO()),
        ):
            tool.main(["say"])
        self.assertIs(say.call_args.kwargs["cut"], True)


class WhenItLooks(unittest.TestCase):
    """GitHub drops scheduled runs, so the schedule asks often and most starts stop early."""

    def setUp(self):
        self.tool = by_path.load(ROOT / "tool" / "live_watch.py")
        self.runs, self.jobs, self.asked = [], {}, []

    def ran(self, hours_ago, ended, *, title="Live Watch", steps=1, jobs=True):
        """A run older than the ones before it, and how its look job ended."""
        run = 1000 - len(self.runs)
        at = f"{NOW - timedelta(hours=hours_ago):%Y-%m-%dT%H:%M:%SZ}"
        self.runs.append({"id": run, "display_title": title, "conclusion": "success"})
        look = {
            "name": self.tool.LOOK,
            "conclusion": ended,
            "started_at": at,
            "steps": [{}] * steps,
        }
        asking = look | {"name": "Is a look due?", "conclusion": "success"}
        self.jobs[run] = [asking, look] if jobs else []

    def gh(self, command, **how):
        self.asked.append(command[-1])
        self.assertLessEqual(how.get("timeout", 999), 30, "a call with no limit")
        if m := re.search(r"/runs/(\d+)/jobs", command[-1]):
            said = {"jobs": self.jobs[int(m[1])]}
        else:
            said = {"workflow_runs": self.runs}
        return subprocess.CompletedProcess(command, 0, json.dumps(said), "")

    def start(self, this_run="1001", gh=None):
        """(due, what the run's page says, the log) of one start by the schedule."""
        with tempfile.TemporaryDirectory() as folder:
            out, page = Path(folder) / "out", Path(folder) / "page"
            page.touch()
            env = {
                "GITHUB_REPOSITORY": "o/r",
                "GITHUB_RUN_ID": this_run,
                "GITHUB_OUTPUT": str(out),
                "GITHUB_STEP_SUMMARY": str(page),
            }
            with (
                mock.patch.dict("os.environ", env),
                mock.patch.object(self.tool.subprocess, "run", gh or self.gh),
                mock.patch.object(self.tool.time, "sleep"),
                mock.patch.object(self.tool, "datetime", wraps=datetime) as clock,
                redirect_stdout(io.StringIO()) as log,
            ):
                clock.now.return_value = NOW
                self.assertEqual(self.tool.main(["ask"]), 0)
            return out.read_text(), page.read_text(), log.getvalue()

    def assertLooks(self, **how):
        due, page, _ = self.start(**how)
        self.assertEqual((due, page), ("due=yes\n", ""))

    def assertUnsure(self, **how):
        due, page, log = self.start(**how)
        self.assertEqual(due, "due=unknown\n")
        self.assertIn(self.tool.UNANSWERED, page)
        self.assertIn("::warning::", log)

    def assertStops(self):
        due, page, _ = self.start()
        self.assertEqual(due, "due=no\n")
        return page

    def before(self, this_run="1001"):
        with mock.patch.object(self.tool.subprocess, "run", self.gh):
            return self.tool.GitHub("o/r").last_watch(this_run)

    def test_a_good_look_under_two_and_a_half_hours_ago_is_enough(self):
        self.ran(2.4, "success")
        self.assertStops()
        self.runs.clear()
        self.ran(2.6, "success")
        self.assertLooks()

    def test_a_start_that_stops_says_nothing_was_looked_at_and_when_the_last_good_look_was(
        self,
    ):
        self.ran(2, "success")
        page = self.assertStops()
        self.assertIn("Nothing was looked at", page)
        self.assertIn("last good look started 24 Dec 2026 07:17 UTC", page)

    def test_runs_that_stopped_early_are_no_looks_however_green(self):
        for n in range(6):
            self.ran(n / 2, "skipped")
        self.ran(3, "success")
        self.assertLooks()
        self.assertEqual(self.before(), NOW - timedelta(hours=3))

    def test_after_a_look_that_failed_the_next_start_looks_again(self):
        for ended in ("failure", "cancelled", "timed_out"):
            with self.subTest(ended=ended):
                self.runs.clear()
                self.ran(0.5, ended)
                self.ran(1, "success")
                self.assertLooks()

    def test_after_two_failed_in_a_row_the_owner_knows_and_looks_go_back_to_every(self):
        self.ran(0.5, "failure")
        self.ran(0.7, "skipped")
        self.ran(1, "failure")
        self.assertIn("The last two looks failed", self.assertStops())
        self.runs.clear()
        self.ran(2.6, "failure")
        self.ran(5.2, "failure")
        self.assertLooks()

    def test_a_failed_look_still_ran_so_the_watch_is_not_late(self):
        self.ran(0.5, "skipped")
        self.ran(1, "failure")
        self.ran(14, "success")
        self.assertEqual(self.before(), NOW - timedelta(hours=1))

    def test_a_look_still_going_counts_until_its_jobs_limit(self):
        self.ran(0.5, None)
        self.ran(4, "success")
        page = self.assertStops()
        self.assertIn("One is going now", page)
        self.assertIn("24 Dec 2026 05:17 UTC", page)

    def test_a_rehearsal_or_a_run_replaced_while_it_waited_is_no_look(self):
        self.ran(0.2, "success", title=self.tool.REHEARSAL)
        self.ran(0.3, "cancelled", steps=0)
        self.ran(0.4, None, jobs=False)
        self.ran(5, "success")
        self.assertLooks()
        self.assertEqual(self.before(), NOW - timedelta(hours=5))

    def test_the_watch_before_is_not_this_run_nor_one_started_after_it(self):
        self.ran(0, "success")
        self.ran(0.1, "success")
        self.ran(13, "success")
        self.assertEqual(self.before("999"), NOW - timedelta(hours=13))

    def test_it_asks_about_main_only_and_a_handful_of_runs(self):
        for n in range(20):
            self.ran(n / 2, "skipped")
        self.assertUnsure()
        self.assertIn("live-watch.yml/runs?branch=main&", self.asked[0])
        self.assertLessEqual(len(self.asked), 15)

    def test_the_look_before_is_always_within_the_runs_it_asks_about(self):
        starts = self.tool.EVERY / timedelta(minutes=30)
        self.assertGreater(self.tool.ASKED, starts + 1)

    def test_when_github_cannot_say_nobody_knows_if_a_look_is_due_and_it_says_why(self):
        self.ran(1, "success")
        good = self.jobs[1000][1]

        def refused(command, **_how):
            return subprocess.CompletedProcess(command, 1, "", "HTTP 502")

        def silent(command, **_how):
            raise subprocess.TimeoutExpired(command, 30)

        def answers(text):
            return lambda command, **_how: subprocess.CompletedProcess(
                command, 0, text, ""
            )

        for gh in (refused, silent, *map(answers, ("", "<html>", "[]", "{}", "7"))):
            with self.subTest(gh=gh):
                self.assertUnsure(gh=gh)
        for nonsense in (
            {"started_at": "soon"},
            {"started_at": "2031-01-01T00:00:00Z"},
        ):
            with self.subTest(nonsense=nonsense):
                self.jobs[1000] = [good | nonsense]
                self.assertUnsure()

    def test_what_could_stay_due_for_ever_is_not_known(self):
        for looks in (
            [],
            [(0.5, "skipped")] * 20,
            [(0.8, None), (1, "success")],
            [(0.5, "cancelled"), (1, "cancelled"), (1.5, "success")],
            [(0.5, "neutral")],
            [(0.5, "failure"), (1, "cancelled"), (1.5, "failure")],
            [(0.5, "cancelled"), (1, "failure"), (1.5, "cancelled")],
        ):
            with self.subTest(looks=looks):
                self.runs.clear()
                for look in looks:
                    self.ran(*look)
                self.assertUnsure()


def hours_of(cron):
    """The hours of a cron line, "*/6" and "1-5,7" among them."""
    hours = []
    for part in cron.split()[1].split(","):
        span, _, step = part.partition("/")
        first, _, last = span.replace("*", "0-23").partition("-")
        hours += range(int(first), int(last or first) + 1, int(step or 1))
    return hours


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

    def looks_when(self, **said):
        """Whether the look job runs, by its own condition."""
        text = re.search(r"if: >-\n\s+\$\{\{ (.*?) \}\}", self.job("watch"), re.S)
        assert text
        words = {
            "!cancelled()": "True",
            "github.event_name": repr(said.get("event", "schedule")),
            "github.event.schedule": repr(said.get("cron", "")),
            "needs.ask.outputs.due": repr(said.get("due", "")),
            "github.ref": repr(said.get("ref", "refs/heads/main")),
            "inputs.rehearse": repr(said.get("rehearse", "")),
            "&&": "and",
            "||": "or",
        }
        code = " ".join(text[1].split())
        for word, value in words.items():
            self.assertIn(word, code)
            code = code.replace(word, value)
        return bool(eval(code, {"__builtins__": {}}))  # noqa: S307 (our own file)

    def test_off_main_it_can_only_rehearse(self):
        off = {"event": "workflow_dispatch", "ref": "refs/heads/x"}
        self.assertFalse(self.looks_when(**off))
        self.assertTrue(self.looks_when(**off, rehearse="down"))

    def test_a_day_of_unanswered_questions_is_eight_looks_not_forty_eight(self):
        starts = []
        for cron in re.findall(r'cron:\s*"([^"]+)"', self.code):
            starts += [cron] * len(hours_of(cron))
        self.assertEqual(len(starts), 48)
        for due in ("unknown", ""):  # it could not tell; it broke
            with self.subTest(due=due):
                looks = [cron for cron in starts if self.looks_when(cron=cron, due=due)]
                self.assertEqual(len(looks), 8)
                self.assertEqual(len(set(looks)), 2, "one line left out is silence")
        self.assertTrue(all(self.looks_when(cron=c, due="yes") for c in starts))
        self.assertFalse(any(self.looks_when(cron=c, due="no") for c in starts))
        self.assertTrue(self.looks_when(event="workflow_dispatch"))
        self.assertIn(
            "UNANSWERED: ${{ github.event_name == 'schedule'"
            " && needs.ask.outputs.due != 'yes' }}\n",
            self.job("say"),
        )

    def job(self, name):
        return re.split(r"(?m)^  (?=\w+:$)", self.code.split(f"\n  {name}:\n")[1])[0]

    def test_only_the_schedule_asks(self):
        self.assertIn(
            "    if: github.event_name == 'schedule' && github.ref == 'refs/heads/main'\n",
            self.job("ask"),
        )
        self.assertIn("    needs: ask\n", self.job("watch"))

    def test_the_job_that_asks_reads_runs_and_touches_no_live_address(self):
        ask = self.job("ask")
        self.assertNotIn("ORIGIN", ask)
        self.assertEqual(re.findall(r"live_watch\.py (\w+)", ask), ["ask"])
        self.assertEqual(
            re.findall(r"(\w+): (?:read|write)\b", ask), ["contents", "actions"]
        )
        self.assertNotIn("actions: read", self.job("watch"))
        self.assertIn("looks at nothing", ask)
        self.assertIn("      due: ${{ steps.ask.outputs.due }}\n", ask)
        self.assertRegex(
            ask, r"\n        id: ask\n(        .*\n)*?.*live_watch\.py ask"
        )
        self.assertIn("        continue-on-error: true", ask)

    def test_the_tool_knows_the_look_its_limit_and_a_rehearsal_by_the_files_words(self):
        tool = by_path.load(ROOT / "tool" / "live_watch.py")
        watch = self.job("watch")
        self.assertRegex(watch, rf"(?m)^    name: {re.escape(tool.LOOK)}\s*$")
        (limit,) = re.findall(r"(?m)^    timeout-minutes: (\d+)", watch)
        self.assertEqual(tool.GOING, timedelta(minutes=int(limit)))
        title, mark = tool.REHEARSAL.split(" (")
        self.assertIn(
            f"run-name: {title}${{{{ inputs.rehearse && ' ({mark}' }}}}\n", self.code
        )

    def test_a_red_look_still_reaches_the_job_that_says_so(self):
        self.assertIn("needs: [ask, watch]", self.code)
        self.assertIn(
            "    if: ${{ !cancelled() && needs.watch.result != 'skipped' }}\n",
            self.code,
        )

    def test_a_look_past_its_limit_is_a_failed_step_not_a_cancelled_job(self):
        job, step = map(int, re.findall(r"timeout-minutes: (\d+)", self.job("watch")))
        self.assertLess(step, job)

    def test_a_rehearsal_a_run_by_hand_and_the_schedule_never_replace_each_other(self):
        self.assertIn(
            "group: live-watch${{ inputs.rehearse && '-rehearsal'"
            " || github.event_name == 'workflow_dispatch' && '-by-hand' || '' }}\n",
            self.code,
        )
        self.assertIn("  cancel-in-progress: false\n", self.code)


if __name__ == "__main__":
    unittest.main()
