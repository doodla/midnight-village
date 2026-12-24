"""Which build `just tap-hold` plays (tool/tap_hold/run.sh): the one players get unless
asked, with phone-frames' switch, flags and headers (tool/phone_frames/build_kind.sh); and
that a phone which ran another gives no verdict.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import asyncio
import contextlib
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "tap_hold"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import app_server  # noqa: E402
import test_phone_build as phone_build  # noqa: E402
from waits import BOUND  # noqa: E402

with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import check

PRETEND = phone_build.PRETEND | {
    "uv": """case "$*" in
  *"app_server.py check no colon"*) exit 2 ;;
  *"import socket"*) echo 4322 ;;
  *"app_server.py serve"*) exec sleep 60 ;;
  *tap_hold/check.py*) until grep -q "app_server.py serve" "$SAID"; do sleep 0.02; done ;;
esac""",
    "build": 'mkdir -p "$1"',
}


SERVE = "uv .*/app_server.py serve "
PLAY = "uv .* tool/tap_hold/check.py "


class RunSh(unittest.TestCase):
    """run.sh itself, with nothing built, served or played."""

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        (self.dir / "bin").mkdir()
        for name, does in PRETEND.items():
            tool = self.dir / "bin" / name
            tool.write_text(
                f'#!/usr/bin/env bash\necho "{name} $*" >> "$SAID"\n{does}\n'
            )
            tool.chmod(0o755)

    def run_it(self, *args, **env):
        """(its exit code, what it asked for, a command a line)"""
        said = self.dir / "said"
        said.write_text("")
        ours = ("PHONE_FRAMES_", "TAP_HOLD_", "WEB_BUILD_")
        clean = {k: v for k, v in os.environ.items() if not k.startswith(ours)}
        asked = {
            "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}",
            "SAID": str(said),
            "TAP_HOLD_PORT": "4321",
            "WEB_BUILD_CACHE": str(self.dir / "cache"),
            "WEB_BUILD_COMMAND": "build",
        }
        done = subprocess.run(
            [str(ROOT / "tool" / "tap_hold" / "run.sh"), *args],
            env={**clean, **asked, **env},
            capture_output=True,
            text=True,
            timeout=BOUND,
        )
        self.printed = done.stdout + done.stderr
        return done.returncode, said.read_text().splitlines()

    def one(self, words, **env):
        code, lines = self.run_it(**env)
        self.assertEqual(code, 0, self.printed)
        (line,) = [x for x in lines if re.match(words, x)]
        return line

    def served(self, **env):
        line = self.one(SERVE, **env)
        return app_server.headers(line.split(" serve ")[1].split(" ", 2)[2])

    def test_plain_plays_the_build_players_get_served_as_they_get_it(self):
        self.assertIn(
            " ".join([*phone_build.live_flags(), "--release"]), self.one("build ")
        )
        self.assertEqual(self.served(), phone_build.live_headers())
        self.assertIn("--build wasm --thread own ", self.one(PLAY))

    def test_the_javascript_build_on_request(self):
        js = {"PHONE_FRAMES_BUILD": "js"}
        built = self.one("build ", **js)
        self.assertNotIn("--wasm", built)
        self.assertIn("--no-web-resources-cdn", built)
        self.assertEqual(self.served(**js), phone_build.live_headers())
        self.assertIn("--build js ", self.one(PLAY, **js))

    def test_the_recorded_break_is_put_in_either_build(self):
        for kind in ("wasm", "js"):
            with self.subTest(kind=kind):
                built = self.one("build ", PHONE_FRAMES_BUILD=kind, TAP_HOLD_BREAK="1")
                self.assertIn("--dart-define=tap_hold_break=true", built)

    def test_files_that_could_not_be_packed_are_no_miss(self):
        (self.dir / "bin" / "node").write_text("#!/usr/bin/env bash\nexit 1\n")
        code, lines = self.run_it()
        self.assertEqual(code, 2)
        self.assertEqual([x for x in lines if re.match(PLAY, x)], [])

    def test_a_setting_it_does_not_know_starts_nothing(self):
        for env in (
            {"PHONE_FRAMES_BUILD": "dart2js"},
            {"PHONE_FRAMES_HEADERS": "no colon"},
        ):
            with self.subTest(env=env):
                code, lines = self.run_it(**env)
                self.assertEqual(code, 2)
                self.assertEqual([x for x in lines if x.startswith("just ")], [])


class Phone:
    """A phone whose page says which build it ran, and has no game to play."""

    def __init__(self, ran):
        self.film, self.width, self.inflight = None, 412, 0
        self.cdp, self.page = mock.AsyncMock(), mock.AsyncMock()
        self.page.evaluate.return_value = ran
        self.want = mock.AsyncMock()

    async def seen(self, *_):
        return 1

    async def touch(self, *_):
        pass


class TheBuildThatRan(unittest.TestCase):
    def played(self, *asked, **ran):
        """check.py's exit code and words for a phone that `ran` this build."""
        ran = {"build": "wasm", "own_thread": True, "isolated": True, "files": {}} | ran
        browser = mock.AsyncMock()
        started = mock.MagicMock()
        context = browser.new_context.return_value
        context.new_page.return_value.on = mock.MagicMock()
        started.return_value.__aenter__.return_value.chromium.launch = mock.AsyncMock(
            return_value=browser
        )
        said = io.StringIO()
        argv = ["check.py", "--api", "http://a", "--app", "http://b", *asked]
        with (
            mock.patch.object(check, "async_playwright", started),
            mock.patch.object(check, "Bots", lambda *_: mock.AsyncMock()),
            mock.patch.object(check, "Page", lambda *_: Phone(ran)),
            mock.patch.object(check.Run, "quiet", mock.AsyncMock()),
            mock.patch.object(check.Run, "record", mock.AsyncMock()),
            mock.patch.object(
                check.Run,
                "type_name",
                mock.AsyncMock(side_effect=LookupError("the game went on")),
            ),
            mock.patch.object(sys, "argv", argv),
            contextlib.redirect_stdout(said),
            contextlib.redirect_stderr(said),
            self.assertRaises(SystemExit) as ended,
        ):
            check.main()
        self.opened = browser.new_context.call_args.kwargs
        self.scripts = [
            c.args[0]
            for c in context.new_page.return_value.add_init_script.call_args_list
        ]
        return ended.exception.code, said.getvalue()

    def test_the_build_asked_for_is_said_and_played(self):
        _, said = self.played("--build", "wasm", "--thread", "own")
        self.assertIn(
            "[tap-hold] WebAssembly build ran, drawing on a thread of its own", said
        )
        self.assertIn("the game went on", said)
        _, said = self.played("--build", "js", build="js", own_thread=False)
        self.assertIn(
            "[tap-hold] JavaScript build ran, drawing on the page's thread", said
        )
        self.assertIn("the game went on", said)

    def test_the_phone_opens_it_as_phone_frames_does(self):
        self.played()
        self.assertEqual(self.opened["service_workers"], "block")
        self.assertIn(check.OWING, self.scripts)

    def test_another_build_or_drawing_path_is_no_verdict(self):
        for asked, ran in (
            (("--build", "wasm"), {"build": "js", "own_thread": False}),
            (("--build", "js"), {}),
            (("--build", "wasm"), {"own_thread": False, "isolated": False}),
            ((), {"build": "js", "own_thread": False}),
            (("--build", "wasm"), {"build": None, "own_thread": False}),
        ):
            with self.subTest(asked=asked, ran=ran):
                code, said = self.played(*asked, **ran)
                self.assertEqual(code, 2)
                self.assertIn("could not be played: it is to measure the", said)
                self.assertNotIn("the game went on", said)


class ALongTouch(unittest.TestCase):
    """`check.long_ms`: a face shown only while held, after quick touches whose frames
    came a second apart (a clock's, on a page that keeps up)."""

    def ms(self, build, asked=0):
        part = next(p for p in check.PARTS if p.while_held)
        hold = check.hold_ms(part)
        return check.long_ms(part, hold, [{"frames": [0, 1000, 2000]}], build, asked)

    def test_the_players_build_is_held_no_longer_for_a_clock(self):
        self.assertEqual(self.ms("wasm"), 500)

    def test_the_javascript_build_is_held_past_its_slow_frames(self):
        self.assertGreater(self.ms("js"), 1000 * check.lift_frames())

    def test_a_length_asked_for_is_the_length(self):
        self.assertEqual([self.ms(b, 800) for b in ("wasm", "js")], [800, 800])


class ATouchHasSettled(unittest.TestCase):
    """The WebAssembly build's page begins a frame that its drawing thread still owes."""

    def settled(self, *reads):
        """How many of the page's `reads` (check.DRAWN) it took."""
        phone = Phone({})
        phone.page.evaluate = mock.AsyncMock(side_effect=reads)
        toucher = check.Toucher(mock.AsyncMock(P=phone), mock.MagicMock())
        with mock.patch.object(check.asyncio, "sleep", mock.AsyncMock()):
            asyncio.run(toucher.settle())
        return phone.page.evaluate.call_count

    def test_not_while_a_picture_is_owed(self):
        self.assertEqual(self.settled([1, 0, 9, 1], [2, 0, 9, 0]), 2)
        self.assertEqual(self.settled([1, 600, 0, 1], [2, 700, 0, 0]), 2)

    def test_at_once_when_none_is(self):
        self.assertEqual(self.settled([1, 0, 9, 0]), 1)


if __name__ == "__main__":
    unittest.main()
