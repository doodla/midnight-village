# The slowed-clock recorder (from the design session, 29 Nov 2026; scratch, not a repo tool)

Built on `tool/tap_hold/run.sh` (own backend via harness-serve, cached release web build) with a script that imports `Run` from `tool/phone_frames/moments.py`, `RECORDER, Page` from `page_probe.py`, `UA, Bots` from `phone_frames.py`; plays host + 3 bots to 04, then records the 04 to 06 change. Flags it had: `--slow 24`, `--throttle 4` (CPU 4x), `--hold-through`, `--bots 3`, `--dpr 2`, `--out <dir>`.

## Trick 1: slow the app's clock without touching the app
Flutter web takes every frame's time from requestAnimationFrame. An init script scales the timestamp handed to callbacks:

```js
(() => {
  const raf = window.requestAnimationFrame.bind(window);
  let real = null, app = null;
  window.__slow = 1;
  window.requestAnimationFrame = (cb) => raf((t) => {
    if (real === null) { real = t; app = t; }
    else if (t !== real) { app += (t - real) / window.__slow; real = t; }
    cb(app);
  });
})();
```
`page.add_init_script(SLOW)` before the app loads; play to the moment at full speed, then `page.evaluate("window.__slow = 24")` just before the action and back to 1 after.

## Trick 2: record with CDP screencast, not trace screenshots
`Page.startScreencast` with `{"format":"jpeg","quality":70,"everyNthFrame":1,"maxWidth":822,"maxHeight":1568}`, ack each `Page.screencastFrame`, save with its timestamp. This machine gives about 4 real frames a second, so at 24x: one frame per 10-12 ms of app time, about 36 frames for a 450 ms move.

## What it does NOT show
- Dropped frames and jank: the slow clock hides them. It proves what is drawn at each moment, not smoothness.
- Wall-clock things run at real speed: the countdown races in slowed clips; server pushes and bot moves arrive "early" relative to animations; Dart `Timer`/`Future.delayed` are NOT slowed (only frame time). A hold timer fires 24x "sooner" in app-frame terms: time presses in real ms, read results in app time.
- Timing a touch against a server event is hit and miss (the mid-turn case took three tries): stamp what actually happened and read that, not the intent.
