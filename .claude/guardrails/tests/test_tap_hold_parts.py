"""tool/tap_hold/: every hold the app uses is a part the browser check touches.

A file under frontend/lib that builds a hold primitive or hands one a hold
(`parts.USES`) is covered by a part of `parts.PARTS` naming that file and that use,
so a new hold on a screen cannot go unchecked. Not counted (read from the code,
`parts.uses`): a hold primitive's own file, and a call whose tap and hold do the
same (`onTap: f, onLongPress: f`), where a quick touch taken for a hold does what
the tap would.

The check plays the game with phone-frames' Run, which must find every option it reads
though this tool's own parser does not know them. Two checks at once play on two
servers (port.sh)."""

import asyncio
import contextlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from collections import Counter
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "tap_hold"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import moments  # noqa: E402
import parts  # noqa: E402
from waits import BOUND  # noqa: E402


def check_args(*argv):
    """The arguments tool/tap_hold/check.py plays with, from its own command line."""
    played = {}

    async def play(args):
        played["args"] = args
        return []

    absent = ("playwright", "playwright.async_api", "httpx")
    with mock.patch.dict(sys.modules, {n: mock.MagicMock() for n in absent}):
        import check

        with (
            mock.patch.object(check, "play", play),
            mock.patch.object(check, "verdicts", lambda _: ([], [])),
            mock.patch.object(check, "print", create=True),
            mock.patch.object(sys, "argv", ["check.py", *argv]),
            contextlib.suppress(SystemExit),
        ):
            check.main()
    return played["args"]


class PlayedWithPhoneFramesRun(unittest.TestCase):
    def test_an_opening_goes_through_with_this_tools_arguments(self):
        args = check_args("--api", "http://a", "--app", "http://b")
        phone = mock.AsyncMock(film=None, width=412)
        ran = {"build": "js", "own_thread": False, "isolated": False, "files": {}}
        phone.page.evaluate.return_value = ran
        run = moments.Run(args, phone, None, {}, False)
        run.quiet = run.record = mock.AsyncMock()
        asyncio.run(run.cold("first screen", "/", ["words"]))
        self.assertEqual(run.ran, ran)

    def test_every_option_a_run_reads_has_a_value_for_a_caller_without_it(self):
        read = set(
            re.findall(
                r"self\.args\.(\w+)",
                (ROOT / "tool/phone_frames/moments.py").read_text(),
            )
        )
        self.assertEqual(
            read - set(moments.UNSAID),
            {"app"},
            "tool/phone_frames/moments.py: Run reads an option that another caller"
            " (tool/tap_hold/check.py) may not have. Fix: give it a value in UNSAID",
        )

    def test_every_value_filled_in_is_an_option_of_phone_frames(self):
        # Else phone-frames could lose an option and play on with the value filled in.
        absent = ("playwright", "playwright.async_api", "httpx")
        with mock.patch.dict(sys.modules, {n: mock.MagicMock() for n in absent}):
            import phone_frames
        options = vars(phone_frames.options().parse_args([]))
        self.assertEqual(
            set(moments.UNSAID) - set(options),
            set(),
            "tool/phone_frames/moments.py: UNSAID fills in what phone_frames.py's own"
            " options() does not have. Fix: give the option back, or drop it from UNSAID",
        )


class TapHoldParts(unittest.TestCase):
    def test_every_hold_in_the_app_is_a_part(self):
        covered = Counter((p.file, p.use) for p in parts.PARTS)
        used = Counter((f, u) for f, u, _ in parts.uses())
        lines = {(f, u): line for f, u, line in parts.uses()}
        missing = [
            f"frontend/lib/{f}:{lines[(f, u)]}: `{u}` is a hold the tap/hold check does not "
            f"touch. Fix: add a Part to tool/tap_hold/parts.py (its file, `{u}`, its hold "
            "time's constant, the words to find it, what a tap and a hold do)"
            for (f, u), n in used.items()
            if covered[(f, u)] < n
        ]
        self.assertEqual(missing, [], "\n".join(missing))

    def test_every_part_is_still_in_the_app(self):
        used = {(f, u) for f, u, _ in parts.uses()}
        gone = [
            f"tool/tap_hold/parts.py: {p.name}: frontend/lib/{p.file} no longer uses `{p.use}`. "
            "Fix: point the part at where the hold is now, or remove it"
            for p in parts.PARTS
            if (p.file, p.use) not in used
        ]
        self.assertEqual(gone, [], "\n".join(gone))

    def test_a_part_behind_a_switch_is_touched_in_a_build_with_it_on(self):
        self.assertEqual(parts.switches("")[0], "", "the app as it is, first")
        played = [p for s in parts.switches("") for p in parts.wanted("", s)]
        self.assertEqual(
            sorted(p.name for p in played), sorted(p.name for p in parts.PARTS)
        )
        bold = next(p for p in parts.PARTS if p.file.endswith("board/bold_night.dart"))
        self.assertEqual(parts.switches(bold.name), [bold.switch])
        self.assertNotIn(bold, parts.wanted("", ""))
        self.assertEqual(check_args("--api", "a", "--app", "b").switch, "")
        script = (ROOT / "tool" / "tap_hold" / "run.sh").read_text()
        self.assertIn("--dart-define=$switch", script)
        self.assertIn('--switch "$switch"', script)

    def test_every_part_is_reached_by_the_game_the_check_plays(self):
        check = (ROOT / "tool" / "tap_hold" / "check.py").read_text()
        for p in parts.PARTS:
            self.assertIn(f'"{p.name}"', check)

    def test_hold_times_come_from_the_code(self):
        for p in parts.PARTS:
            if not p.hold[0].startswith("flutter:"):
                self.assertGreater(parts.hold_ms(p), 0, p.name)

    def test_a_tap_and_a_hold_doing_the_same_is_read_from_the_call(self):
        same = "RoleCard(\n  onTap: () => onRead(role),\n  onLongPress: () => onRead(role),\n)"
        other = "RoleCard(\n  onTap: () => onAdd(role),\n  onLongPress: () => open(role),\n)"
        self.assertTrue(parts.same_both_ways(same, same.index("onLongPress")))
        self.assertFalse(parts.same_both_ways(other, other.index("onLongPress")))


@unittest.skipUnless(
    shutil.which("flock"), "without flock every check takes a free port"
)
class TwoChecksAtOnce(unittest.TestCase):
    """The second played on the first one's server, and lost it when the first ended."""

    # `free` and `taken` answer as on a machine where no server is up yet.
    CHOOSE = (
        "uv() { case $* in *connect_ex*) return 1;; *) echo 40404;; esac; };"
        ' . "$1"; echo "$api_port"; read -r _'
    )

    def choosing(self, tmp, **env):
        env = {k: v for k, v in os.environ.items() if k != "TAP_HOLD_PORT"} | env
        port_sh = str(ROOT / "tool" / "tap_hold" / "port.sh")
        run = subprocess.Popen(
            ["bash", "-euo", "pipefail", "-c", self.CHOOSE, "bash", port_sh],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            env=env | {"TMPDIR": tmp},
        )
        assert run.stdin and run.stdout
        self.addCleanup(run.communicate)
        return run, run.stdout.readline().strip()

    def test_each_has_its_own_port_and_the_usual_one_comes_free_again(self):
        with tempfile.TemporaryDirectory() as tmp:
            first, port = self.choosing(tmp)
            self.assertEqual(port, "18777")
            self.assertEqual(self.choosing(tmp)[1], "40404", "port.sh: the lock")
            self.assertEqual(self.choosing(tmp, TAP_HOLD_PORT="5")[1], "5")
            first.stdin.close()
            first.wait(BOUND)
            self.assertEqual(self.choosing(tmp)[1], "18777")


if __name__ == "__main__":
    unittest.main()
