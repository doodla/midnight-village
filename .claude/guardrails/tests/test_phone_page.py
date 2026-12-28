"""When phone-frames may stop looking at the screen (tool/phone_frames/page_probe.py):
its page scripts, run in Node with a pretend page and drawing thread; no browser.

The WebAssembly build draws on a thread of its own: its page's frame ends, and the
picture comes later. "g1 Drunk: night pick Left" was lost in two runs of three because
the measured pass looked at the screen in between.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import json
import shutil
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import app_server  # noqa: E402
import page_probe  # noqa: E402
from waits import BOUND  # noqa: E402

# Its two packages are the bench's own (run.sh brings them): nothing here plays a game.
with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import phone_frames

PAGE = """
let clock = 0;
const performance = {now: () => clock};
class Worker {
  constructor() { this.heard = []; }
  addEventListener(kind, f) { this.heard.push(f); }
  postMessage(data) {}
  answers(data) { for (const f of this.heard) f({data}); }
}
const window = {__pf: {frames: []}};
const thread = new Worker();
const frame = (at) => { clock = at; window.__pf.frames.push([at, 40, 40]); };
const asks = (at) => { clock = at; thread.postMessage({x: 'renderPictures'}); };
const drawn = (at) => { clock = at; thread.answers({x: 'onRenderComplete'}); };
"""


def said(answer, *steps):
    """What the page's function `answer` returns after `steps`, in Node."""
    script = "\n".join(
        [PAGE, page_probe.OWING, *steps, f"console.log(JSON.stringify(({answer})()));"]
    )
    done = subprocess.run(
        ["node", "-e", script], capture_output=True, text=True, timeout=BOUND
    )
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


def still(*steps, at):
    """How long (ms) the page says its screen has been still at `at`, after `steps`."""
    return said(page_probe.STILL, *steps, f"clock = {at};")


@unittest.skipUnless(shutil.which("node"), "Node runs the page's scripts")
class Still(unittest.TestCase):
    def test_a_screen_is_not_still_while_the_drawing_thread_owes_a_picture(self):
        # The lost run: the lift's last frame at 80287, its picture not drawn until 81066.
        lift = ("frame(80287);", "asks(80290);")
        self.assertEqual(still(*lift, at=80940), 0)

    def test_a_picture_just_drawn_has_not_reached_the_screen(self):
        lift = ("frame(80287);", "asks(80290);", "drawn(81066);")
        self.assertEqual(still(*lift, at=81070), 0)
        self.assertEqual(still(*lift, at=81066 + page_probe.SHOWN), 929)

    def test_a_clock_that_ticks_each_second_still_leaves_a_gap(self):
        # Counted from the page's frame, not from the end of its drawing: a tick drawn
        # in 0.5 s would else leave 0.5 s, and the wait would never see its 0.6.
        tick = ("frame(1000);", "asks(1010);", "drawn(1500);")
        self.assertEqual(still(*tick, at=1900), 900)

    def test_a_build_that_draws_in_its_own_frame_waits_for_the_frame_alone(self):
        self.assertEqual(still("frame(1000);", at=1700), 700)

    def test_a_page_with_no_frame_yet_is_still(self):
        self.assertEqual(still(at=5), 1e9)


@unittest.skipUnless(shutil.which("node"), "Node runs the page's scripts")
class Slow(unittest.TestCase):
    """The last picture owed for longer than a caret's beat, by when it was drawn."""

    SLOW = "() => window.__pfOwed.slow"

    def test_only_a_picture_owed_past_a_beat_is_kept(self):
        caret = ("asks(1000);", "drawn(1300);")
        self.assertEqual(said(self.SLOW, *caret), 0)
        long = ("asks(2010);", "drawn(4240);")
        self.assertEqual(said(self.SLOW, *long, "asks(4400);", "drawn(4600);"), 4240)

    def test_pictures_are_answered_in_the_order_they_were_asked(self):
        steps = ("asks(1000);", "asks(1400);", "drawn(1450);", "drawn(1850);")
        self.assertEqual(said(self.SLOW, *steps), 0)


@unittest.skipUnless(shutil.which("node"), "Node runs the page's scripts")
class Memory(unittest.TestCase):
    def test_the_drawing_librarys_memory_is_read_in_either_build(self):
        skwasm = "window._flutter_skwasmInstance = {wasmMemory: new WebAssembly.Memory({initial: 2})};"
        canvaskit = "window.flutterCanvasKit = {HEAPU8: new Uint8Array(70)};"
        for steps, size in (((), 0), ((skwasm,), 2 * 65536), ((canvaskit,), 70)):
            with self.subTest(steps=steps):
                self.assertEqual(said(page_probe.LIBRARY_MEMORY, *steps), size)

    def test_the_recorder_samples_it(self):
        self.assertIn("_flutter_skwasmInstance", page_probe.RECORDER)
        self.assertNotIn("LIBRARY_MEMORY()", page_probe.RECORDER)


class GuestOnly(unittest.TestCase):
    def test_guest_alone_without_a_film(self):
        args = phone_frames.options().parse_args(["--guest", "--table", "owners"])
        plan, legs, games = phone_frames.planned(args)
        self.assertEqual((legs, games), ({"guest"}, 1))
        self.assertIsNone(plan.names)
        listing = phone_frames.script.describe("owners", guest=True)
        self.assertIn("guest Troublemaker: the host plays again -> 02", listing)
        self.assertNotIn("g1 Minion", listing)
        args.moments = "09 pick Bea"
        plan, legs, games = phone_frames.planned(args)
        self.assertEqual(plan.names, {"guest Troublemaker: 09 pick Bea"})
        self.assertEqual(plan.last, "guest Troublemaker: 09 pick Bea")
        self.assertEqual((legs, games), ({"guest"}, 1))

    def test_eight_seats_with_a_bot_host(self):
        args = phone_frames.options().parse_args(["--guest", "--table", "eight"])
        self.assertEqual(phone_frames.planned(args)[1:], ({"guest"}, 1))
        listing = phone_frames.script.describe("eight", guest=True)
        self.assertIn("guest: 02 Gus joins", listing)
        self.assertIn("guest Troublemaker: the host deals", listing)

    def test_guest_without_script_is_refused(self):
        args = phone_frames.options().parse_args(["--guest", "--table", "wakers"])
        with self.assertRaisesRegex(LookupError, "no guest game"):
            phone_frames.planned(args)

    def test_film_still_includes_host_unless_guest_only(self):
        args = phone_frames.options().parse_args(["--film", "out"])
        self.assertEqual(phone_frames.planned(args)[1], {"host", "guest"})
        args.guest = True
        self.assertEqual(phone_frames.planned(args)[1], {"guest"})


class Pages(unittest.TestCase):
    def opened(self, measuring):
        """(the page's scripts, what its context was asked for, what its session was)"""
        page = mock.AsyncMock()
        page.on = mock.Mock()
        ctx = mock.AsyncMock()
        ctx.new_page.return_value = page
        cdp = mock.AsyncMock()
        cdp.on = mock.Mock()
        ctx.new_cdp_session.return_value = cdp
        browser = mock.AsyncMock()
        browser.new_context.return_value = ctx
        args = argparse.Namespace(
            width=412, dpr=2.625, trace="", slow_at="", cpu=4, seeded=mock.AsyncMock()
        )
        asyncio.run(phone_frames.phone(browser, args, measuring))
        scripts = [c.args[0] for c in page.add_init_script.call_args_list]
        sent = dict(c.args for c in cdp.send.call_args_list if len(c.args) == 2)
        return scripts, browser.new_context.call_args.kwargs, sent

    def test_a_card_a_screen_readers_tap_left_up_is_put_down_once(self):
        # Up, the button under it is faded: the map pass kept a picture without it.
        for there, touches in ((None, 1), ({"x": 0}, 0)):
            with self.subTest(there=there):
                page = page_probe.Page.__new__(page_probe.Page)
                page.page, page.touch = mock.AsyncMock(), mock.AsyncMock()
                page.page.evaluate.return_value = there
                box = {"x": 10, "y": 20, "w": 100, "h": 40}
                asyncio.run(page.put_down("hidden", box))
                self.assertEqual(page.touch.await_count, touches)
                if touches:
                    page.touch.assert_awaited_once_with(60, 40)

    def test_both_passes_count_the_pictures_owed(self):
        for measuring in (False, True):
            with self.subTest(measuring=measuring):
                self.assertTrue(page_probe.OWING in self.opened(measuring)[0])

    def test_a_game_keeps_the_apps_worker_out_in_both_passes(self):
        for measuring in (False, True):
            with self.subTest(measuring=measuring):
                asked = self.opened(measuring)[1]
                self.assertEqual(asked.get("service_workers"), "block")

    def test_the_games_network_is_the_file_servers(self):
        net = app_server.PHONE
        self.assertEqual((net["latency"], net["down"]), (150, 9e6 / 8))
        self.assertIs(phone_frames.NET, net)
        self.assertIs(app_server.NETS["phone"], net)
        sent = self.opened(True)[2]["Network.emulateNetworkConditions"]
        self.assertEqual(sent["uploadThroughput"], net["up"])


if __name__ == "__main__":
    unittest.main()
