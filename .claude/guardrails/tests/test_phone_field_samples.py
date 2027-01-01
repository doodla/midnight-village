"""Quiet-recorder comparisons use only local measured pages and fixed labels."""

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
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import checks  # noqa: E402
import field_samples  # noqa: E402
import page_probe  # noqa: E402

with mock.patch.dict(
    sys.modules,
    {k: mock.MagicMock() for k in ("httpx", "playwright", "playwright.async_api")},
):
    import phone_frames


APP = "http://127.0.0.1:5099"
API = "http://localhost:8000"
POST = "POST /api/onuw/games/·/vote/"
LOCK = "vote tap main_button"
PICK = "vote tap vote_slip " + POST


def sample(**fields):
    return {
        "v": 1,
        "commit": "abcdef0",
        "end": "end_board",
        "env": {"isolated": True, "renderer": "skwasm", "agent": "private"},
        "frames": {"vote": {"frames": 14, "over_50": 2, "over_100": 1}},
        "taps": {LOCK: {"n": 2, "shown": [0, 6.2]}, PICK: {"n": 1, "answer": [170]}},
        **fields,
    }


def collect(bodies, enabled=True, measured=True):
    page = mock.AsyncMock()
    page.evaluate.side_effect = [{}, bodies]
    phone = SimpleNamespace(page=page, compositor_ms=[])
    args = SimpleNamespace(field_samples=enabled)
    run = phone_frames.Run(args, phone, None, {}, measured)
    asyncio.run(run.collect())
    return run.rec


class Samples(unittest.TestCase):
    def test_counts_one_pair_of_vote_changes_without_retaining_the_labels(self):
        changes = {
            "talk > vote (socket phase_change)": {"n": 1},
            "vote > end (none)": {"n": 1},
        }
        saved = field_samples.sanitize(sample(screens=changes))
        self.assertTrue(saved["both_vote_edges"])
        self.assertNotIn("phase_change", str(saved))
        for wrong in (
            {},
            {"vote > end (none)": {"n": 1}},
            dict(changes, **{"join > vote (none)": {"n": 1}}),
            dict(changes, **{"vote > end (none)": {"n": 2}}),
        ):
            self.assertFalse(
                field_samples.sanitize(sample(screens=wrong))["both_vote_edges"]
            )
        changes["vote > end (none)"]["n"] = True
        self.assertIsNone(field_samples.sanitize(sample(screens=changes)))

    def test_reconstructs_only_allowed_labels_and_numbers(self):
        data = sample(
            vote_transport={"lock": {"socket": 2, "accepted": 1, "private": "private"}},
            lost_taps={"vote": {"lost": 1}, "private": {"lost": 3}},
            failed={POST: {"server_error": 1}, "POST /private/": {"no_answer": 2}},
        )
        data["taps"]["vote tap main_button POST /private/"] = {"n": 1}
        data["taps"][LOCK]["body"] = "private"
        data["frames"]["vote"]["private"] = "private"
        data["frames"]["private"] = data["frames"]["vote"]
        got = field_samples.sanitize(data)
        self.assertNotIn("private", json.dumps(got))
        self.assertEqual(got["taps"], sample()["taps"])
        self.assertEqual(got["frames"], sample()["frames"])
        self.assertEqual(got["vote_transport"], {"lock": {"socket": 2, "accepted": 1}})
        self.assertEqual(got["lost_taps"], {"vote": {"lost": 1}})
        self.assertEqual(got["failed"], {POST: {"server_error": 1}})

    def test_only_canvas_after_a_failed_wasm_start_can_report_a_fallback(self):
        env = {"renderer": "canvaskit", "isolated": True}
        self.assertIsNone(field_samples.sanitize(sample(env=env))["fallback"])
        env["fallback"] = "wasm_start_failed"
        self.assertEqual(
            field_samples.sanitize(sample(env=env))["fallback"], "wasm_start_failed"
        )
        self.assertIsNone(
            field_samples.sanitize(sample(env={**env, "renderer": "skwasm"}))
        )
        self.assertIsNone(
            field_samples.sanitize(sample(env={**env, "fallback": "private"}))
        )

    def test_impossible_data_is_never_zero_or_a_pass(self):
        suspect = [
            None,
            "not JSON",
            json.dumps(sample(v=True)),
            json.dumps(sample(end="private")),
            json.dumps(sample(env={"renderer": "skwasm", "isolated": 1})),
            json.dumps(
                sample(frames={"vote": {"frames": 2, "over_50": 1, "over_100": 2}})
            ),
            json.dumps(sample(frames={"vote": {"frames": 2}})),
            json.dumps(sample(vote_transport={"lock": {"socket": -1}})),
            json.dumps(sample(taps={LOCK: {"n": 1, "shown": [12, 14]}})),
        ]
        for value in (True, -1, float("nan"), float("inf"), 3_600_001, "private", {}):
            suspect.append(json.dumps(sample(taps={LOCK: {"n": 1, "shown": [value]}})))
        result = collect(suspect)
        self.assertEqual(result["field_samples"], [])
        self.assertEqual(result["field_samples_invalid"], len(suspect))

    def test_summary_order_and_consistent_build_only(self):
        bodies = [json.dumps(sample(end="hidden")), json.dumps(sample())]
        got = collect(bodies)
        self.assertEqual(
            [x["end"] for x in got["field_samples"]], ["hidden", "end_board"]
        )
        self.assertEqual(got["field_commit"], "abcdef0")
        self.assertEqual(got["field_samples_invalid"], 0)
        for commit in ("123456", "7654321", "private", "a" * 41, None):
            mixed = collect([*bodies, json.dumps(sample(commit=commit))])
            self.assertNotIn("field_commit", mixed)
            self.assertNotIn("private", json.dumps(mixed))
        self.assertEqual(collect([])["field_samples"], [])
        self.assertNotIn("field_samples", collect(bodies, measured=False))
        self.assertNotIn("field_samples", collect(bodies, enabled=False))

    def test_failed_uploads_count_once_and_their_keys_are_discarded(self):
        original = json.dumps(sample(delivery_id="a" * 32, end="disconnect"))
        other = json.dumps(sample(delivery_id="b" * 32))
        result = collect([original, original, other])
        self.assertEqual(result["field_samples_invalid"], 0)
        self.assertEqual(
            [row["end"] for row in result["field_samples"]], ["disconnect", "end_board"]
        )
        self.assertNotIn("delivery_id", str(result))

    def test_only_explicit_local_sessions_install_the_probe(self):
        parser = phone_frames.options()
        page = mock.AsyncMock()
        args = parser.parse_args([])
        asyncio.run(field_samples.install(page, args, True))
        page.add_init_script.assert_not_called()
        args = parser.parse_args(["--field-samples", "--app", APP, "--api", API])
        asyncio.run(field_samples.install(page, args, True))
        page.add_init_script.assert_awaited_once()
        for other in (
            "https://midnight.invalid",
            API + "@host.invalid",
            "http://127.0.0.1.invalid",
            API + "/api/",
            "http://localhost:65536",
        ):
            for app, api in ((other, API), (APP, other)):
                with self.subTest(app=app, api=api), self.assertRaises(LookupError):
                    field_samples.require_local(app, api)
        field_samples.require_local("http://[::1]:8080", API + "/")

    def test_raw_files_name_the_option_and_live_origins_fail_before_play(self):
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "result.json"
            args = [
                "phone-frames",
                "--field-samples",
                "--app",
                APP,
                "--deck-scroll",
                "--out",
                str(out),
                "--api",
            ]
            for api, code in (("https://live.invalid", 2), (API, 0)):
                with (
                    mock.patch.object(sys, "argv", [*args, api]),
                    mock.patch.object(
                        phone_frames, "play", return_value=([], "gpu", None)
                    ) as play,
                    contextlib.redirect_stdout(io.StringIO()),
                    contextlib.redirect_stderr(io.StringIO()),
                    self.assertRaises(SystemExit) as exit_,
                ):
                    phone_frames.main()
                self.assertEqual(exit_.exception.code, code)
                if code:
                    play.assert_not_called()
            raw = json.loads(out.with_suffix(".raw.json").read_text())
            self.assertIs(raw["profile"]["field_samples"], True)

    def test_beacons_are_not_commands_or_replies(self):
        handlers = {}
        page = mock.Mock()
        page.on.side_effect = lambda event, f: handlers.setdefault(event, []).append(f)
        phone = page_probe.Page(page, mock.Mock())
        for path in (field_samples.BEACON, "/api/onuw/games/1/vote/"):
            request = mock.Mock(method="POST", url=API + path)
            request.timing = {"startTime": 1000, "responseEnd": 42}
            for event in ("request", "requestfinished"):
                for listener in handlers[event]:
                    listener(request)
        self.assertEqual(checks.actions(phone.sent, 0), ["POST /onuw/games/{n}/vote/"])
        self.assertEqual([r[0] for r in phone.requests], [request.url])
        self.assertEqual(phone.inflight, 0)

    @unittest.skipUnless(shutil.which("node"), "Node runs the page probe")
    def test_probe_keeps_only_measured_local_blobs_and_never_sends_elsewhere(self):
        for measured in (False, True):
            page = mock.AsyncMock()
            args = SimpleNamespace(app=APP, api=API, field_samples=True)
            asyncio.run(field_samples.install(page, args, measured))
            script = page.add_init_script.await_args.args[0]
            program = f"""
            const location = new URL('{APP}/play/');
            const window = {{}}; window.top = window;
            const sent = [];
            window.fetch = async (url, init) => {{ sent.push(url); return 204; }};
            const navigator = {{sendBeacon(url, body) {{ sent.push(url); return true; }}}};
            {script};
            const endpoint = '{API}/api/observe/summary/';
            for (const url of [endpoint, endpoint + '?private', endpoint + 'extra',
                    'http://localhost:8001/api/observe/summary/',
                    'https://live.invalid/api/observe/summary/'])
              navigator.sendBeacon(url, new Blob(['sample']));
            (async () => {{
              const opts = {{body: new Blob(['upload'])}};
              await window.fetch(endpoint, opts);
              await window.fetch('https://live.invalid/api/observe/summary/', opts).catch(() => {{}});
              const samples = window.__pfField ? await ({field_samples._READ})() : null;
              console.log(JSON.stringify([sent, samples]));
            }})();
            """
            raw = subprocess.check_output(["node", "-e", program], timeout=5)
            self.assertEqual(
                json.loads(raw),
                [
                    [API + field_samples.BEACON] * 2,
                    ["sample", "upload"] if measured else None,
                ],
            )


if __name__ == "__main__":
    unittest.main()
