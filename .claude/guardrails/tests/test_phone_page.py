"""When phone-frames may stop looking at the screen (tool/phone_frames/page_probe.py):
its page scripts, run in Node with a pretend page and drawing thread; no browser.

The WebAssembly build draws on a thread of its own: its page's frame ends, and the
picture comes later. "g1 Drunk: night pick Left" was lost in two runs of three because
the measured pass looked at the screen in between.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import argparse
import asyncio
import contextlib
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "chrome_bench"))
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import opening_vitals  # noqa: E402

import app_server  # noqa: E402
import event_timing  # noqa: E402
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
class OpeningVitals(unittest.TestCase):
    BROWSER = """
    let changed;
    const document = {hidden: false, addEventListener: (_, f) => changed = f};
    const paint = 'largest-contentful-paint', shift = 'layout-shift';
    const active = {};
    class PerformanceObserver {
      static supportedEntryTypes = [paint, shift];
      constructor(callback) { this.callback = callback; this.pending = []; }
      observe({type, buffered}) { if (buffered) active[type] = this; }
      send(entries, lost = 0) {
        this.callback({getEntries: () => entries}, this, {droppedEntriesCount: lost});
      }
      takeRecords() { return this.pending; }
      disconnect() {}
    }
    """

    def observe(self, steps="", *, before=""):
        return said(
            opening_vitals.READ, self.BROWSER, before, opening_vitals.OBSERVER, steps
        )

    def test_last_candidate_and_only_the_fixed_classification_leave_the_page(self):
        got = self.observe("""
            const details = {id: 'a player', url: 'a table', text: 'a card'};
            active[paint].send([{startTime: 20, element: {closest: () => true}}]);
            active[paint].pending = [{...details, startTime: 102,
              element: {...details, closest: id => id === '#mv-name'}}];
        """)
        self.assertEqual(
            got,
            {
                "lcp": {"ms": 102, "source": "form", "candidates": 2},
                "cls": {"score": 0, "shifts": 0},
            },
        )

    def test_peak_session_across_batches_without_recent_input(self):
        got = self.observe("""
            const step = (startTime, value = .01) => ({startTime, value});
            active[shift].send([step(0), step(999), step(1800), step(2700)]);
            active[shift].send([{...step(2800, .8), hadRecentInput:true},
                                step(3600), step(4500)]);
            active[shift].pending = [step(5000, .3), step(5100, .1),
                                     step(6100, .2)];
        """)
        self.assertEqual(got["cls"]["shifts"], 9)
        self.assertAlmostEqual(got["cls"]["score"], 0.4)
        self.assertEqual(got["lcp"]["candidates"], 0)
        self.assertIsNone(got["lcp"]["ms"])

    def test_missing_entries_and_hidden_visits_do_not_receive_zeroes(self):
        unknown = {"lcp": None, "cls": None}
        hidden = "document.hidden = true; changed(); document.hidden = false;"
        self.assertEqual(self.observe(hidden), unknown)
        self.assertEqual(
            self.observe(
                "active[shift].send([], 1);",
                before="PerformanceObserver.supportedEntryTypes = [shift];",
            ),
            unknown,
        )


@unittest.skipUnless(shutil.which("node"), "Node runs the page's scripts")
class EventTiming(unittest.TestCase):
    BROWSER = """
    const PerformanceEventTiming = {prototype: {interactionId: 0}};
    let send, options, pending = [];
    class PerformanceObserver {
      static supportedEntryTypes = ['event'];
      constructor(callback) { send = entries => callback({getEntries: () => entries}); }
      observe(init) { options = init; }
      takeRecords() { return pending; }
      disconnect() {}
    }
    """

    def test_one_maximum_per_interaction_including_queued_entries(self):
        data = said(
            page_probe.SNAPSHOT,
            self.BROWSER,
            event_timing.OBSERVER,
            """
            if (options.durationThreshold !== 16 || !options.buffered || options.type !== 'event')
              throw new Error('wrong Event Timing options');
            send([{interactionId: 0, duration: 900}, {interactionId: 7, duration: 16},
                  {interactionId: 14, duration: 200, target: 'private', name: 'click'}]);
            send([{interactionId: 7, duration: 240}, {interactionId: 7, duration: 208}]);
            pending = [{interactionId: 7, duration: 32}, {interactionId: 21, duration: 16}];
            """,
        )
        self.assertEqual(
            data["event_timing"], {"observed": 3, "slowest_ms": 240, "over_200_ms": 1}
        )

    def test_slow_interactions_keep_only_the_longest_events_numeric_timings(self):
        data = said(
            page_probe.SNAPSHOT,
            self.BROWSER,
            event_timing.OBSERVER,
            """
            send([{interactionId: 7, duration: 216, startTime: 80},
                  {interactionId: 14, duration: 200, startTime: 120},
                  {interactionId: 21, duration: 240, startTime: 700,
                   processingStart: 710, processingEnd: 943}]);
            send([{interactionId: 21, duration: 208, startTime: 750},
                  {interactionId: 28, duration: 208, startTime: 0}]);
            pending = [{interactionId: 7, duration: 272, startTime: 145,
                        processingStart: 160, processingEnd: 190,
                        get target() {throw new Error('must not read DOM');},
                        get name() {throw new Error('must not read input');}}];
            """,
        )
        self.assertEqual(
            data["event_timing"],
            {
                "observed": 4,
                "slowest_ms": 272,
                "over_200_ms": 3,
                "slow_events": [
                    {
                        "start_ms": 145,
                        "duration_ms": 272,
                        "input_wait_ms": 15,
                        "processing_ms": 30,
                        "presentation_ms": 227,
                    },
                    {
                        "start_ms": 700,
                        "duration_ms": 240,
                        "input_wait_ms": 10,
                        "processing_ms": 233,
                        "presentation_ms": 0,
                    },
                    {"start_ms": 0, "duration_ms": 208},
                ],
            },
        )

    def test_detail_limit_keeps_the_worst_and_preserves_whole_page_counts(self):
        timing = said(
            page_probe.SNAPSHOT,
            self.BROWSER,
            event_timing.OBSERVER,
            """send(Array.from({length: 67}, (_, i) =>
                 ({interactionId: i + 1, startTime: i, duration: 208 + 8 * i})));""",
        )["event_timing"]
        self.assertEqual((timing["observed"], timing["over_200_ms"]), (67, 67))
        self.assertEqual(len(timing["slow_events"]), 64)
        self.assertEqual(timing["slow_events"][0]["duration_ms"], 736)
        self.assertEqual(timing["slow_events"][-1]["start_ms"], 3)

    def test_absence_of_support_differs_from_no_qualifying_events(self):
        def collect(*steps):
            data = said(page_probe.SNAPSHOT, *steps, event_timing.OBSERVER)
            return data["event_timing"]

        self.assertIsNone(collect())
        missing = "delete PerformanceEventTiming.prototype.interactionId;"
        self.assertIsNone(collect(self.BROWSER, missing))
        self.assertEqual(
            collect(self.BROWSER), {"observed": 0, "slowest_ms": None, "over_200_ms": 0}
        )


@unittest.skipUnless(shutil.which("node"), "Node runs the page's scripts")
class Answers(unittest.TestCase):
    def test_rematch_checks_the_caption_even_if_the_qr_code_comes_first(self):
        page = """
        const node = (role, y) => ({
          getAttribute: key => key === 'role' ? role : (role === 'img' ? 'Scan to join' : ''),
          getBoundingClientRect: () => ({x: 0, y, width: 80, height: 20}),
          innerText: role === 'img' ? '' : 'Scan to join',
          childElementCount: role === 'img' ? 0 : 1,
          querySelector: () => role === 'group' ? {} : null
        });
        const nodes = [node('group', 0), node('img', 0)];
        const document = {querySelector: () => ({querySelectorAll: () => nodes})};
        """
        answer = f"() => ({page_probe.FIND_ANY})(['Scan to join', 0])"
        self.assertIsNone(said(answer, page))
        caption = said(answer, page, "nodes.push(node('', 90));")
        self.assertEqual(caption["y"], 90)


@unittest.skipUnless(shutil.which("node"), "Node runs the page's scripts")
class Still(unittest.TestCase):
    def test_drawing_jobs_pair_in_order_and_ignore_other_workers(self):
        self.assertEqual(
            said(
                "() => window.__pfOwed.jobs",
                "drawn(800);",
                "asks(1000);",
                "asks(1100);",
                "thread.answers({id: 1, bitmap: null});",
                "drawn(1200);",
                "drawn(1400);",
                "asks(1600);",
            ),
            [[1000, 1200], [1100, 1400]],
        )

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


class Plans(unittest.TestCase):
    def test_deck_scroll_measures_only_six_drags_then_checks_the_card(self):
        options = phone_frames.options()
        plan, legs, games = phone_frames.planned(options.parse_args(["--deck-scroll"]))
        self.assertEqual((legs, games), ({"host"}, 0))
        self.assertEqual(len(plan.names), 6)
        self.assertEqual(
            plan.names, set(phone_frames.script.describe(scroll=True).splitlines())
        )
        self.assertEqual(plan.last, "03 add a Minion")
        self.assertFalse(plan.wants(plan.last))
        for extra in (["--guest"], ["--moments", "Start"], ["--film", "path"]):
            with self.subTest(extra=extra), self.assertRaises(LookupError):
                phone_frames.planned(options.parse_args(["--deck-scroll", *extra]))

    def test_host_profile_counts_only_games_the_table_can_deal(self):
        for name, games in (("eight", 1), ("wakers", 2), ("owners", 3), ("four", 3)):
            with self.subTest(table=name):
                args = phone_frames.options().parse_args(["--table", name])
                _, legs, count = phone_frames.planned(args)
                self.assertEqual((legs, count), ({"join", "host"}, games))

    def test_an_empty_run_is_refused_but_a_lobby_only_selection_is_valid(self):
        for options in (["--games", "-1"], ["--games", "0"], ["--moments", ","]):
            with self.subTest(options=options), self.assertRaises(LookupError):
                phone_frames.planned(phone_frames.options().parse_args(options))
        args = phone_frames.options().parse_args(
            ["--games", "0", "--moments", "Start a table"]
        )
        self.assertEqual(phone_frames.planned(args)[1:], ({"host"}, 0))

    def test_full_run_records_expected_pages_even_if_one_was_lost(self):
        # Only the host recording survived. Every host moment is present.
        host = phone_frames.script.expected(1, "eight", False, {"host"})
        run = SimpleNamespace(
            rec={
                "frames": [],
                "loaf": [],
                "lt": [],
                "runtime_events": {"pageerror": 0, "crash": 0, "console_error": 0},
            },
            moments=[
                {"name": name, "kind": "screen", "t0": i, "t1": i + 1}
                for i, name in enumerate(host)
            ],
            gave_up=[],
            checked={},
            ran=None,
        )
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "test.json"
            args = ["phone_frames", "--table", "eight", "--api", "api", "--app", "app"]
            with (
                mock.patch.object(sys, "argv", [*args, "--out", str(out)]),
                mock.patch.object(
                    phone_frames, "play", return_value=([run], "test", None)
                ),
                contextlib.redirect_stdout(io.StringIO()),
                self.assertRaises(SystemExit),
            ):
                phone_frames.main()
            raw = json.loads(out.with_suffix(".raw.json").read_text())
            result = json.loads(out.read_text())
        self.assertEqual(raw["profile"]["games"], 1)
        self.assertIs(raw["profile"]["runtime_counts"], True)
        self.assertEqual(
            raw["profile"]["expected"],
            ["first screen by a link (join)", "join screen", *host],
        )
        self.assertIsNone(result["summary"])
        self.assertEqual(result["summary_unavailable"], "missing moments")
        self.assertEqual(phone_frames.results(raw, raw["profile"]), result)

    def test_a_film_expects_both_games_but_no_untimed_watches_or_waits(self):
        names = phone_frames.script.expected(1, "eight", True, {"host", "guest"})
        self.assertIn("g1 Seer: 09 Vote for", names)
        self.assertIn("guest Troublemaker: 09 Vote for", names)
        self.assertIn("guest Troublemaker: 12 end board", names)
        self.assertNotIn("guest Troublemaker: 09 its clock", names)
        self.assertNotIn("g1 Seer: night -> talk", names)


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
    def test_retained_memory_is_read_only_after_collection(self):
        dev = mock.Mock()
        dev.send = mock.AsyncMock(side_effect=[{}, {"usedSize": 97}, {"nodes": 50}])
        result = asyncio.run(page_probe.Page(mock.Mock(), dev).retained())
        self.assertEqual(
            dev.send.await_args_list,
            [
                mock.call("HeapProfiler.collectGarbage"),
                mock.call("Runtime.getHeapUsage"),
                mock.call("Memory.getDOMCounters"),
            ],
        )
        self.assertEqual(result, {"heap": {"usedSize": 97}, "dom": {"nodes": 50}})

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
                with mock.patch.object(asyncio, "sleep", new_callable=mock.AsyncMock):
                    asyncio.run(page.put_down("hidden", box))
                self.assertEqual(page.touch.await_count, touches)
                if touches:
                    page.touch.assert_awaited_once_with(60, 40)

    def test_a_late_cover_on_rematch_does_not_get_tapped_open_again(self):
        page = page_probe.Page.__new__(page_probe.Page)
        page.page, page.touch = mock.AsyncMock(), mock.AsyncMock()
        page.page.evaluate.side_effect = [None, None, {"x": 10}]
        with mock.patch.object(asyncio, "sleep", new_callable=mock.AsyncMock):
            asyncio.run(page.put_down("hidden", {"x": 10, "y": 20, "w": 100, "h": 40}))
        page.touch.assert_not_awaited()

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
