"""A film as designed (`just play-through --driven`), without a browser: the page's clock
(driven.CLOCK, run in Node) moves only by our steps and is the real one before and after;
the clip (designed.py) gives every step its picture and starts both sides together.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool" / "phone_frames"))
import base_film  # noqa: E402
import designed  # noqa: E402
import driven  # noqa: E402
import play_through  # noqa: E402

# A page whose real time and frames we hold: `real(ms)` lets it pass.
PAGE = """
let clock = 1000, frames = [], waits = [], n = 0;
const real = async (ms) => {
  for (let t = 0; t < ms; t += 10) {
    clock += 10;
    const due = waits.filter(w => w.at <= clock);
    waits = waits.filter(w => w.at > clock);
    for (const w of due) w.cb();
    const f = frames; frames = [];
    for (const cb of f) cb(clock);
    await null; await null;
  }
};
const performance = {now: () => clock};
const window = globalThis;
Date.now = () => 5e12 + clock;
window.requestAnimationFrame = (cb) => { frames.push(cb); return ++n; };
window.setTimeout = (cb, ms) => { waits.push({cb, at: clock + (ms || 0), n: ++n}); return n; };
window.clearTimeout = (id) => { waits = waits.filter(w => w.n !== id); };
"""


def page(script):
    """What `script` says, in a pretend page with the driven clock in it."""
    code = f"(async () => {{ {PAGE} {driven.CLOCK} {script} }})()"
    done = subprocess.run(["node", "-e", code], capture_output=True, text=True)
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


STEP = "const step = async () => { const s = window.__pfClock.step(1000 / 60); await real(20); return s; };"


@unittest.skipUnless(shutil.which("node"), "needs node")
class TheClock(unittest.TestCase):
    def test_driven_it_moves_by_our_steps_however_long_a_drawing_takes(self):
        said = page(
            STEP + "const C = window.__pfClock, at = []; C.drive();"
            "const tick = (t) => { at.push(t); requestAnimationFrame(tick); };"
            "requestAnimationFrame(tick);"
            "for (let i = 0; i < 3; i++) { await step(); await real(400); }"
            "console.log(JSON.stringify(at.map(t => Math.round(t - 1000))));"
        )
        self.assertEqual(said, [17, 33, 50])

    def test_a_timer_rings_when_the_app_s_time_reaches_it(self):
        said = page(
            STEP + "window.__pfClock.drive(); const rang = [];"
            "setTimeout(() => rang.push(Math.round(performance.now() - 1000)), 40);"
            "await real(900); rang.push('waits');"
            "for (let i = 0; i < 3; i++) await step();"
            "console.log(JSON.stringify(rang));"
        )
        self.assertEqual(said, ["waits", 40])

    def test_let_go_it_is_the_real_time_again_and_nothing_is_lost(self):
        said = page(
            STEP + "const C = window.__pfClock, saw = []; C.drive();"
            "setTimeout(() => saw.push('timer'), 500);"
            "requestAnimationFrame(() => saw.push('frame'));"
            "await real(800); const held = saw.length; C.free(); await real(20);"
            "console.log(JSON.stringify([held, saw.sort(), performance.now() === C.real()]));"
        )
        self.assertEqual(said, [0, ["frame", "timer"], True])

    def test_a_step_still_under_way_when_it_is_let_go_changes_nothing(self):
        said = page(
            STEP + "const C = window.__pfClock; C.drive();"
            "const late = C.step(1000 / 60); C.free(); await real(100); await late;"
            "console.log(JSON.stringify(performance.now() === C.real()));"
        )
        self.assertTrue(said)

    def test_the_tool_s_own_clock_stays_the_real_one(self):
        said = page(
            "const C = window.__pfClock; C.drive(); await real(500);"
            "console.log(JSON.stringify([performance.now(), C.real()]));"
        )
        self.assertEqual(said, [1000, 1500])


def line(ms, name, count=1):
    return {"ms": ms, "file": name, "count": count, "kind": "motion"}


class TheClip(unittest.TestCase):
    def test_every_step_has_its_picture_and_a_still_one_is_held(self):
        lines = [line(467, "a"), line(483, "b"), line(533, "c")]
        self.assertEqual(designed.steps(lines), ["a", "b", "b", "b", "c"])

    def test_both_sides_start_together_and_the_shorter_stands(self):
        shown = designed.plan(["a", "b"], ["x"])
        self.assertEqual([s[:2] for s in shown[:2]], [("a", "x"), ("b", "x")])
        self.assertEqual(len(shown), 2 + 2 * designed.SLOWER)

    def test_it_says_in_the_picture_what_it_is(self):
        self.assertIn("As designed", designed.SAYS)
        self.assertTrue(designed.FONT.is_file())


class TheOption(unittest.TestCase):
    def args(self, *words):
        return play_through.options().parse_args(list(words))

    def test_it_reaches_the_tool_that_plays(self):
        cmd = play_through.command(self.args("--moments", "a", "--driven"), Path("o"))
        self.assertEqual(cmd[-3:], ["--driven", "--cpu", "1"])
        self.assertNotIn("--driven", play_through.command(self.args(), Path("o")))

    def test_main_s_film_as_designed_is_another_film(self):
        keys = [
            base_film.key(self.args("--moments", "a", *more), "m", "t")
            for more in ((), ("--driven",))
        ]
        self.assertNotEqual(*map(base_film.film_name, keys))

    def test_it_names_its_moments(self):
        self.assertEqual(play_through.main(["--driven"]), 2)


if __name__ == "__main__":
    unittest.main()
